// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {IPoolManager, SwapParams, ModifyLiquidityParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {CurrencyLibrary, Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {LiquidityAmounts} from "@uniswap/v4-core/test/utils/LiquidityAmounts.sol";
import {Constants} from "@uniswap/v4-core/test/utils/Constants.sol";
import {IPositionManager} from "@uniswap/v4-periphery/src/interfaces/IPositionManager.sol";
import {EasyPosm} from "./utils/libraries/EasyPosm.sol";

import {InstitutionalSentinelHook} from "../src/InstitutionalSentinelHook.sol";
import {IConfidentialIdentityRegistry} from "../src/interfaces/IConfidentialIdentityRegistry.sol";
import {MockIdentityRegistry} from "./mocks/MockIdentityRegistry.sol";
import {BaseTest} from "./utils/BaseTest.sol";

/// @notice Core test suite for InstitutionalSentinelHook.
///
/// NOTE on sender semantics: In v4, hook callbacks receive `msg.sender` to
/// PoolManager as `sender`. When using router contracts (positionManager,
/// swapRouter), those contract addresses are the `sender`. Tests register
/// the relevant router addresses in the MockIdentityRegistry to simulate
/// institutional routing. Unverified-address tests validate the registry
/// state directly.
contract SentinelHookTest is BaseTest {
    using EasyPosm for IPositionManager;
    using PoolIdLibrary for PoolKey;
    using CurrencyLibrary for Currency;

    InstitutionalSentinelHook hook;
    MockIdentityRegistry registry;

    Currency currency0;
    Currency currency1;
    PoolKey poolKey;
    PoolId poolId;

    address internal owner = makeAddr("owner");
    address internal fakeMM = makeAddr("fakeMM");

    uint24 internal constant BASE_FEE = 30;
    uint24 internal constant PREMIUM_FEE = 100;

    int24 tickLower;
    int24 tickUpper;
    uint256 tokenId;

    function setUp() public {
        deployArtifactsAndLabel();
        (currency0, currency1) = deployCurrencyPair();

        // Deploy mock identity registry
        registry = new MockIdentityRegistry(owner);

        // Deploy hook at address with correct permission flags
        address hookAddr = address(
            uint160(Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG | Hooks.BEFORE_SWAP_FLAG)
                ^ (0x5555 << 144)
        );
        deployCodeTo(
            "InstitutionalSentinelHook.sol:InstitutionalSentinelHook",
            abi.encode(poolManager, address(registry), owner),
            hookAddr
        );
        hook = InstitutionalSentinelHook(hookAddr);

        // Configure hook params
        vm.startPrank(owner);
        hook.setBaseFeeBps(BASE_FEE);
        hook.setCompliancePremiumBps(PREMIUM_FEE);
        // Register swapRouter as whitelisted MM for Path C tests
        hook.setWhitelistedMM(address(swapRouter), true);
        vm.stopPrank();

        // In tests, the positionManager and swapRouter are the msg.sender to PoolManager.
        // We register them as "verified institutions" so the liquidity/swap setUp works.
        // Unverified-sender tests validate the attestationCache state directly.
        vm.startPrank(owner);
        registry.setVerified(address(positionManager), true);
        registry.setVerified(address(swapRouter), true);
        vm.stopPrank();

        // Create pool with dynamic fee flag (required for per-swap fee overrides)
        poolKey = PoolKey({
            currency0: currency0,
            currency1: currency1,
            fee: LPFeeLibrary.DYNAMIC_FEE_FLAG,
            tickSpacing: 60,
            hooks: IHooks(address(hook))
        });
        poolId = poolKey.toId();
        poolManager.initialize(poolKey, Constants.SQRT_PRICE_1_1);

        // Add full-range liquidity via position manager
        tickLower = TickMath.minUsableTick(poolKey.tickSpacing);
        tickUpper = TickMath.maxUsableTick(poolKey.tickSpacing);

        uint128 liquidityAmount = 100e18;
        (uint256 amount0Expected, uint256 amount1Expected) = LiquidityAmounts.getAmountsForLiquidity(
            Constants.SQRT_PRICE_1_1,
            TickMath.getSqrtPriceAtTick(tickLower),
            TickMath.getSqrtPriceAtTick(tickUpper),
            liquidityAmount
        );

        (tokenId,) = positionManager.mint(
            poolKey,
            tickLower,
            tickUpper,
            liquidityAmount,
            amount0Expected + 1,
            amount1Expected + 1,
            address(this),
            block.timestamp,
            Constants.ZERO_BYTES
        );
    }

    // ── Path A: Tier 1 Institutional Swap (swapRouter is verified) ───────────

    function test_PathA_Tier1_NoDebtLogged() public {
        address tokenIn = Currency.unwrap(currency0);
        int256 debtBefore = hook.retailDebtLedger(tokenIn);

        // swapRouter is registered as verified — routes as Path A
        swapRouter.swapExactTokensForTokens({
            amountIn: 1e18,
            amountOutMin: 0,
            zeroForOne: true,
            poolKey: poolKey,
            hookData: Constants.ZERO_BYTES,
            receiver: address(this),
            deadline: block.timestamp + 1
        });

        assertEq(hook.retailDebtLedger(tokenIn), debtBefore, "Debt must not change for Tier 1 swap");
    }

    // ── Path B: Tier 2 Retail — swap from unverified sender ──────────────────

    function test_PathB_Retail_DebtLogged() public {
        // Temporarily mark swapRouter as unverified to simulate retail path
        vm.prank(owner);
        registry.setVerified(address(swapRouter), false);

        address tokenIn = Currency.unwrap(currency0);
        int256 debtBefore = hook.retailDebtLedger(tokenIn);

        swapRouter.swapExactTokensForTokens({
            amountIn: 1e18,
            amountOutMin: 0,
            zeroForOne: true,
            poolKey: poolKey,
            hookData: Constants.ZERO_BYTES,
            receiver: address(this),
            deadline: block.timestamp + 1
        });

        int256 debtAfter = hook.retailDebtLedger(tokenIn);
        assertTrue(debtAfter != debtBefore, "Retail debt should have been logged");
    }

    // ── Path C: Market Maker Clearance ────────────────────────────────────────

    function test_PathC_ClearanceNetsDebt() public {
        // First build up some retail debt
        vm.prank(owner);
        registry.setVerified(address(swapRouter), false);

        address tokenIn = Currency.unwrap(currency0);

        swapRouter.swapExactTokensForTokens({
            amountIn: 1e18,
            amountOutMin: 0,
            zeroForOne: true,
            poolKey: poolKey,
            hookData: Constants.ZERO_BYTES,
            receiver: address(this),
            deadline: block.timestamp + 1
        });

        int256 debtAfterRetail = hook.retailDebtLedger(tokenIn);

        // Re-verify swapRouter so it can act as MM for clearance
        vm.prank(owner);
        registry.setVerified(address(swapRouter), true);

        // Pass CLEARANCE_FLAG hookData to trigger Path C
        bytes memory clearanceData = abi.encode(hook.CLEARANCE_FLAG(), address(swapRouter));

        swapRouter.swapExactTokensForTokens({
            amountIn: 1e18,
            amountOutMin: 0,
            zeroForOne: false,
            poolKey: poolKey,
            hookData: clearanceData,
            receiver: address(this),
            deadline: block.timestamp + 1
        });

        int256 debtAfterClear = hook.retailDebtLedger(tokenIn);
        assertTrue(
            debtAfterClear == 0 || debtAfterClear != debtAfterRetail,
            "Debt should have been netted by clearance"
        );
    }

    // ── Registry State Tests ──────────────────────────────────────────────────

    function test_UnverifiedAddress_IsNotInCache() public {
        address randomWallet = makeAddr("randomWallet");
        assertFalse(registry.attestationCache(randomWallet), "Random wallet should not be verified");
    }

    function test_FrozenInstitution_FlaggedInCache() public {
        vm.prank(owner);
        registry.setFreezeStatus(address(positionManager), true);

        assertTrue(registry.freezeCache(address(positionManager)), "Frozen flag should be set in cache");
    }

    function test_FakeMM_NotWhitelisted() public {
        assertFalse(hook.isWhitelistedMM(fakeMM), "fakeMM should not be whitelisted");
    }

    function test_NotWhitelistedMM_PathCReverts() public {
        // Encode a clearance flag with a non-whitelisted MM address
        bytes memory fakeData = abi.encode(hook.CLEARANCE_FLAG(), fakeMM);

        vm.expectRevert();
        swapRouter.swapExactTokensForTokens({
            amountIn: 1e18,
            amountOutMin: 0,
            zeroForOne: true,
            poolKey: poolKey,
            hookData: fakeData,
            receiver: address(this),
            deadline: block.timestamp + 1
        });
    }
}
