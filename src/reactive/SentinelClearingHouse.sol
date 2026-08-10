// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

// ─────────────────────────────────────────────────────────────────────────────
// SentinelClearingHouse.sol
//
// Reactive Smart Contract (RSC) — deployed on the Reactive Network's ReactVM.
// NOT deployed on the origin chain (Base/Arbitrum).
//
// Subscribes to RetailImbalanceLogged events emitted by InstitutionalSentinelHook.
// When the per-token retail swap count exceeds RETAIL_SWAP_THRESHOLD and the
// minimum block interval has elapsed, emits a Callback event that the Reactive
// runtime routes cross-chain to trigger the whitelisted MM's executeClearance().
// ─────────────────────────────────────────────────────────────────────────────

import {AbstractReactive} from "reactive-lib/abstract-base/AbstractReactive.sol";
import {IReactive} from "reactive-lib/interfaces/IReactive.sol";
import {ISubscriptionService} from "reactive-lib/interfaces/ISubscriptionService.sol";

contract SentinelClearingHouse is AbstractReactive {
    // ── Configuration ─────────────────────────────────────────────────────────

    /// @notice Origin chain ID (84532 = Base Sepolia).
    uint256 public immutable ORIGIN_CHAIN_ID;

    /// @notice InstitutionalSentinelHook address on the origin chain.
    address public immutable HOOK_ADDRESS;

    /// @notice Whitelisted Market Maker whose executeClearance() is called cross-chain.
    address public immutable WHITELISTED_MM;

    /// @notice Mock USDC token address on Base Sepolia.
    address public immutable USDC_TOKEN;

    /// @notice Mock WETH token address on Base Sepolia.
    address public immutable WETH_TOKEN;

    /// @notice Number of retail swaps to accumulate before triggering clearance (fallback).
    uint256 public constant RETAIL_SWAP_THRESHOLD = 10;

    /// @notice Minimum blocks between successive clearance triggers per token.
    uint256 public constant MIN_BLOCK_INTERVAL = 10;

    /// @notice Gas limit forwarded with the cross-chain callback.
    uint64 public constant GAS_LIMIT = 500_000;

    // ── Topic hash ────────────────────────────────────────────────────────────
    // cast keccak "RetailImbalanceLogged(address,address,int256,int256)"
    uint256 private constant RETAIL_IMBALANCE_TOPIC = 0x572686f49da32d417773b322ca10ad829d1a241a0cba7e9e86742193bdf700c9;

    // ── State ─────────────────────────────────────────────────────────────────

    /// @notice Running retail swap count since last clearance, per tokenIn address.
    mapping(address => uint256) public retailSwapCount;

    /// @notice Block number of the last clearance trigger, per tokenIn address.
    mapping(address => uint256) public lastClearBlock;

    /// @notice Owner — only address permitted to call manualTrigger().
    address public owner;

    modifier onlyOwner() {
        require(msg.sender == owner, "Only owner");
        _;
    }

    // ── Constructor ───────────────────────────────────────────────────────────

    constructor(
        uint256 originChainId, 
        address hookAddress, 
        address whitelistedMM, 
        address usdcToken, 
        address wethToken
    ) {
        ORIGIN_CHAIN_ID = originChainId;
        HOOK_ADDRESS = hookAddress;
        WHITELISTED_MM = whitelistedMM;
        USDC_TOKEN = usdcToken;
        WETH_TOKEN = wethToken;
        owner = msg.sender;

        // On Reactive Network deployment (vm == false), subscribe to events.
        // On origin-chain deployment / tests (vm == true), skip the subscription call.
        if (!vm) {
            try ISubscriptionService(payable(address(service))).subscribe(
                originChainId,
                hookAddress,
                RETAIL_IMBALANCE_TOPIC,
                REACTIVE_IGNORE, // topic1 — any tokenIn
                REACTIVE_IGNORE, // topic2 — any tokenOut
                REACTIVE_IGNORE // topic3
            ) {} catch {
                // Ignore failure in local dry-runs/simulations where system contract logic is not available
            }
        }
    }

    // ── IReactive ─────────────────────────────────────────────────────────────

    /// @notice Entry point called by the Reactive Network ReactVM when a subscribed
    ///         event fires on the origin chain. Uses the LogRecord struct from
    ///         reactive-lib v0.2.0.
    function react(LogRecord calldata log) external override vmOnly {
        require(log.chain_id == ORIGIN_CHAIN_ID, "Wrong chain");
        require(log._contract == HOOK_ADDRESS, "Wrong contract");
        require(log.topic_0 == RETAIL_IMBALANCE_TOPIC, "Wrong topic");

        // topic_1 carries tokenIn (indexed address, zero-padded to uint256)
        address tokenIn = address(uint160(log.topic_1));

        // Decode non-indexed fields: (int256 delta, int256 cumulativeDebt)
        (, int256 cumulativeDebt) = abi.decode(log.data, (int256, int256));

        bool thresholdHit = false;
        int256 absDebt = cumulativeDebt < 0 ? -cumulativeDebt : cumulativeDebt;

        if (tokenIn == USDC_TOKEN) {
            // USDC threshold: 10,000 USDC (6 decimals)
            thresholdHit = absDebt >= 10_000_000_000;
        } else if (tokenIn == WETH_TOKEN) {
            // WETH threshold: 2 ETH (18 decimals)
            thresholdHit = absDebt >= 2_000_000_000_000_000_000;
        } else {
            // Fallback: use swap count
            retailSwapCount[tokenIn]++;
            thresholdHit = retailSwapCount[tokenIn] >= RETAIL_SWAP_THRESHOLD;
        }

        bool intervalOk = log.block_number > lastClearBlock[tokenIn] + MIN_BLOCK_INTERVAL;

        if (thresholdHit && intervalOk) {
            retailSwapCount[tokenIn] = 0;
            lastClearBlock[tokenIn] = log.block_number;
            _emitClearanceTrigger(tokenIn, cumulativeDebt);
        }
    }

    // ── Internal ──────────────────────────────────────────────────────────────

    function _emitClearanceTrigger(address tokenIn, int256 cumulativeDebt) internal {
        bytes memory payload = abi.encodeWithSignature(
            "executeClearance(address,address,int256)",
            address(0),
            tokenIn,
            cumulativeDebt
        );
        // Reactive Network routes this Callback event cross-chain to WHITELISTED_MM
        emit Callback(ORIGIN_CHAIN_ID, WHITELISTED_MM, GAS_LIMIT, payload);
    }

    // ── Developer sandbox override ────────────────────────────────────────────

    /// @notice Allows the owner to manually fire a clearance trigger for local
    ///         testing (PRD §7 sandbox spec). Bypasses the event subscription.
    function manualTrigger(address tokenIn, int256 cumulativeDebt) external onlyOwner {
        _emitClearanceTrigger(tokenIn, cumulativeDebt);
    }
}
