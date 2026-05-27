// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

// ─────────────────────────────────────────────────────────────────────────────
// SentinelClearingHouse.sol
//
// Reactive Smart Contract (RSC) — deployed on Reactive Network's ReactVM.
// NOT deployed on the origin chain (Base/Arbitrum).
//
// Subscribes to RetailImbalanceLogged events emitted by InstitutionalSentinelHook
// on the origin chain. When cumulative retail swap count exceeds a threshold,
// emits a callback instructing the whitelisted Market Maker to execute a
// Path C clearing swap.
//
// Note: The encrypted retailDebtLedger values are not directly readable by this
// contract (CoFHE types are opaque to standard EVM). The trigger is based on a
// plaintext swap count from the event, not the encrypted debt amount.
// ─────────────────────────────────────────────────────────────────────────────

// Reactive Network interfaces — replace with actual imports from reactive-lib
// once the dependency is added via: forge install Reactive-Network/reactive-lib
interface IReactive {
    function react(uint256 chainId, address _contract, uint256 topic0, uint256 topic1, uint256 topic2, uint256 topic3, bytes calldata data, uint64 blockNumber, uint64 opCode) external;
}

interface ISubscriptionService {
    function subscribe(uint256 chainId, address _contract, uint256 topic0, uint256 topic1, uint256 topic2, uint256 topic3) external;
}

abstract contract AbstractReactive is IReactive {
    address internal constant SUBSCRIPTION_SERVICE = address(0); // set on Reactive Network deploy
}

/// @title SentinelClearingHouse
/// @notice Reactive Smart Contract that automates the debt clearing trigger.
contract SentinelClearingHouse is AbstractReactive {
    // ── Configuration ─────────────────────────────────────────────────────────

    /// @notice Origin chain ID (e.g. 8453 for Base).
    uint256 public immutable originChainId;

    /// @notice Address of InstitutionalSentinelHook on the origin chain.
    address public immutable hookAddress;

    /// @notice Whitelisted Market Maker to be called for clearing.
    address public immutable whitelistedMM;

    /// @notice Number of retail swaps to accumulate before triggering clearance.
    uint256 public constant RETAIL_SWAP_THRESHOLD = 10;

    // ── State ─────────────────────────────────────────────────────────────────

    /// @notice Running count of retail swaps since last clearance, per tokenIn.
    mapping(address => uint256) public retailSwapCount;

    // ── Topic0 for RetailImbalanceLogged event ────────────────────────────────
    // keccak256("RetailImbalanceLogged(address,address,int256,int256)")
    uint256 constant RETAIL_IMBALANCE_TOPIC = 0x0; // TODO: replace with actual topic hash

    // ── Constructor ───────────────────────────────────────────────────────────

    constructor(uint256 _originChainId, address _hookAddress, address _whitelistedMM) {
        originChainId = _originChainId;
        hookAddress = _hookAddress;
        whitelistedMM = _whitelistedMM;

        // Subscribe to RetailImbalanceLogged events from the hook on origin chain
        // ISubscriptionService(SUBSCRIPTION_SERVICE).subscribe(
        //     _originChainId,
        //     _hookAddress,
        //     RETAIL_IMBALANCE_TOPIC,
        //     type(uint256).max, // any topic1
        //     type(uint256).max, // any topic2
        //     type(uint256).max  // any topic3
        // );
    }

    // ── IReactive ─────────────────────────────────────────────────────────────

    /// @notice Called by the Reactive Network runtime when a subscribed event fires.
    function react(
        uint256 chainId,
        address _contract,
        uint256, /*topic0*/
        uint256, /*topic1*/
        uint256, /*topic2*/
        uint256, /*topic3*/
        bytes calldata data,
        uint64, /*blockNumber*/
        uint64 /*opCode*/
    ) external override {
        require(chainId == originChainId, "Wrong chain");
        require(_contract == hookAddress, "Wrong contract");

        // Decode RetailImbalanceLogged(tokenIn, tokenOut, delta, cumulativeDebt)
        (address tokenIn,,,) = abi.decode(data, (address, address, int256, int256));

        retailSwapCount[tokenIn]++;

        if (retailSwapCount[tokenIn] >= RETAIL_SWAP_THRESHOLD) {
            retailSwapCount[tokenIn] = 0;
            _triggerClearance(tokenIn);
        }
    }

    // ── Internal ──────────────────────────────────────────────────────────────

    function _triggerClearance(address tokenIn) internal {
        // In production: emit a cross-chain callback to the MM's execution endpoint.
        // The MM then calls swap() with hookData = abi.encode(CLEARANCE_FLAG, mmAddress).
        // For now this is a placeholder — the actual Reactive callback mechanism
        // uses emitting a specific event that the Reactive runtime routes cross-chain.
        emit ClearanceTrigger(tokenIn, whitelistedMM);
    }

    // ── Developer sandbox override ────────────────────────────────────────────

    /// @notice Allows a dev wallet to manually trigger clearance during testing.
    /// Per PRD Section 7 sandbox spec.
    function manualTrigger(address tokenIn) external {
        _triggerClearance(tokenIn);
    }

    // ── Events ────────────────────────────────────────────────────────────────

    event ClearanceTrigger(address indexed tokenIn, address indexed marketMaker);
}
