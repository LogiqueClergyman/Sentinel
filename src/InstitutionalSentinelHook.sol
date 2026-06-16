// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {BaseHook} from "@openzeppelin/uniswap-hooks/src/base/BaseHook.sol";

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {IPoolManager, SwapParams, ModifyLiquidityParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "@uniswap/v4-core/src/types/BeforeSwapDelta.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";
import {IConfidentialIdentityRegistry} from "./interfaces/IConfidentialIdentityRegistry.sol";

/// @title InstitutionalSentinelHook
/// @notice Asymmetric dual-accounting pool engine for Uniswap v4.
///
/// Three execution paths in beforeSwap:
///   Path A — Tier 1 (verified institution): baseline fee, no debt logged.
///   Path B — Tier 2 (unverified retail):    premium fee, debt ledger updated, event emitted.
///   Path C — Whitelisted MM clearance:       baseline fee, debt ledger netted.
///
/// Identity gating uses a two-phase attestation cache pattern:
///   - Underlying identity data is encrypted in the CoFHE ConfidentialIdentityRegistry.
///   - The hook reads a pre-computed plaintext bool (O(1) SLOAD) in the hot path.
contract InstitutionalSentinelHook is BaseHook, Ownable {
    // ── Errors ────────────────────────────────────────────────────────────────

    error UnauthorizedInstitutionalLP();
    error InstitutionFrozen();
    error NotWhitelistedMarketMaker();

    // ── Events ────────────────────────────────────────────────────────────────

    /// @notice Emitted on every Tier 2 retail swap. Reactive Network RSC subscribes to this.
    event RetailImbalanceLogged(address indexed tokenIn, address indexed tokenOut, int256 delta, int256 cumulativeDebt);

    /// @notice Emitted when a Market Maker executes a Path C clearing swap.
    event DebtCleared(address indexed marketMaker, address indexed token, int256 amountCleared);

    // ── Constants ─────────────────────────────────────────────────────────────

    /// @dev hookData prefix that identifies a Path C Market Maker clearing swap.
    bytes32 public constant CLEARANCE_FLAG = keccak256("SENTINEL_CLEARANCE_V1");

    // ── State ─────────────────────────────────────────────────────────────────

    /// @notice The identity registry — swapped for MockIdentityRegistry in tests.
    IConfidentialIdentityRegistry public immutable registry;

    /// @notice Baseline fee charged to all swappers (bps). E.g. 30 = 0.30%.
    uint24 public baseFeeBps;

    /// @notice Additional fee charged to unverified Tier 2 swappers (bps). E.g. 100 = 1.00%.
    uint24 public compliancePremiumBps;

    /// @notice Persistent retail debt accumulator per token.
    mapping(address => int256) public retailDebtLedger;

    /// @notice Addresses authorised to execute Path C clearing swaps.
    mapping(address => bool) public isWhitelistedMM;

    // ── Constructor ───────────────────────────────────────────────────────────

    constructor(IPoolManager _poolManager, IConfidentialIdentityRegistry _registry, address _owner)
        BaseHook(_poolManager)
        Ownable(_owner)
    {
        registry = _registry;
    }

    // ── Hook Permissions ──────────────────────────────────────────────────────

    function getHookPermissions() public pure override returns (Hooks.Permissions memory) {
        return Hooks.Permissions({
            beforeInitialize: false,
            afterInitialize: false,
            beforeAddLiquidity: true,
            afterAddLiquidity: false,
            beforeRemoveLiquidity: true,
            afterRemoveLiquidity: false,
            beforeSwap: true,
            afterSwap: false,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: false,
            afterSwapReturnDelta: false,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false
        });
    }

    // ── Hook Callbacks ────────────────────────────────────────────────────────

    /// @notice Gate liquidity additions to verified, non-frozen institutions only.
    function _beforeAddLiquidity(
        address, /* sender */
        PoolKey calldata, /*key*/
        ModifyLiquidityParams calldata, /*params*/
        bytes calldata /*hookData*/
    ) internal view override returns (bytes4) {
        if (!registry.attestationCache(tx.origin)) revert UnauthorizedInstitutionalLP();
        if (registry.freezeCache(tx.origin)) revert InstitutionFrozen();
        return this.beforeAddLiquidity.selector;
    }

    /// @notice Gate liquidity removals — re-checks freeze status to prevent
    /// capital flight if an institution falls out of compliance post-deposit.
    function _beforeRemoveLiquidity(
        address, /* sender */
        PoolKey calldata, /*key*/
        ModifyLiquidityParams calldata, /*params*/
        bytes calldata /*hookData*/
    ) internal view override returns (bytes4) {
        if (registry.freezeCache(tx.origin)) revert InstitutionFrozen();
        return this.beforeRemoveLiquidity.selector;
    }

    /// @notice Asymmetric routing across three execution paths.
    /// @param hookData Optional abi.encode(CLEARANCE_FLAG, mmAddress) for Path C.
    function _beforeSwap(
        address sender,
        PoolKey calldata key,
        SwapParams calldata params,
        bytes calldata hookData
    ) internal override returns (bytes4, BeforeSwapDelta, uint24) {
        // ── Path C: Market Maker Clearance ────────────────────────────────────
        if (hookData.length >= 64) {
            (bytes32 flag, address mm) = abi.decode(hookData, (bytes32, address));
            if (flag == CLEARANCE_FLAG) {
                if (!isWhitelistedMM[mm]) revert NotWhitelistedMarketMaker();
                return _executeClearancePath(key, params, mm);
            }
        }

        // ── Path A: Verified Tier 1 Institution ───────────────────────────────
        if (registry.attestationCache(tx.origin)) {
            return (this.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, baseFeeBps);
        }

        // ── Path B: Unverified Tier 2 Retail ─────────────────────────────────
        return _executeRetailPath(key, params);
    }

    // ── Internal Path Handlers ────────────────────────────────────────────────

    function _executeRetailPath(PoolKey calldata key, SwapParams calldata params)
        internal
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        address tokenIn =
            params.zeroForOne ? Currency.unwrap(key.currency0) : Currency.unwrap(key.currency1);

        int256 delta = params.amountSpecified;
        retailDebtLedger[tokenIn] += delta;

        emit RetailImbalanceLogged(tokenIn, address(0), delta, retailDebtLedger[tokenIn]);

        return (this.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, baseFeeBps + compliancePremiumBps);
    }

    function _executeClearancePath(PoolKey calldata key, SwapParams calldata params, address mm)
        internal
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        // The debt to net is on the OUTPUT token — the one the MM is buying back
        // from the pool. This is the token that retail activity imbalanced.
        address tokenCleared =
            params.zeroForOne ? Currency.unwrap(key.currency1) : Currency.unwrap(key.currency0);

        int256 incoming = params.amountSpecified;
        int256 standing = retailDebtLedger[tokenCleared];

        int256 absIncoming = incoming < 0 ? -incoming : incoming;
        int256 absStanding = standing < 0 ? -standing : standing;
        int256 netted = absIncoming > absStanding ? standing : incoming;
        retailDebtLedger[tokenCleared] -= netted;

        emit DebtCleared(mm, tokenCleared, netted);

        return (this.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, baseFeeBps);
    }

    // ── Admin ─────────────────────────────────────────────────────────────────

    function setBaseFeeBps(uint24 _baseFeeBps) external onlyOwner {
        baseFeeBps = _baseFeeBps;
    }

    function setCompliancePremiumBps(uint24 _premiumBps) external onlyOwner {
        compliancePremiumBps = _premiumBps;
    }

    function setWhitelistedMM(address mm, bool whitelisted) external onlyOwner {
        isWhitelistedMM[mm] = whitelisted;
    }
}
