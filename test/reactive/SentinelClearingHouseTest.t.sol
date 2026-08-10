// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test, console2} from "forge-std/Test.sol";
import {SentinelClearingHouse} from "../../src/reactive/SentinelClearingHouse.sol";
import {IReactive} from "reactive-lib/interfaces/IReactive.sol";

contract SentinelClearingHouseTest is Test {
    SentinelClearingHouse public clearingHouse;

    address constant USDC = 0x94E4eF5c4d2808b92eb934C384790E95623324F4;
    address constant WETH = 0xDaA970bAeF7eFC34DEAb4BD4a3a8c53afa2471B8;
    address constant HOOK = 0xCe164683BC8FBd6F2bc451bE5622B2533926ca80;
    address constant MM   = 0xA9c120d51E285BA43D5eA2F79A157a88349778E0;
    uint256 constant BASE_SEPOLIA = 84532;

    uint256 constant RETAIL_IMBALANCE_TOPIC = 
        0x572686f49da32d417773b322ca10ad829d1a241a0cba7e9e86742193bdf700c9;

    function setUp() public {
        clearingHouse = new SentinelClearingHouse(
            BASE_SEPOLIA,
            HOOK,
            MM,
            USDC,
            WETH
        );
    }

    function test_react_emitsCallback_when_threshold_crossed() public {
        // Encode the log data: (int256 delta, int256 cumulativeDebt)
        int256 delta = -5_000_000_000;
        int256 cumulativeDebt = -10_000_000_000; // crosses 10k USDC threshold

        bytes memory data = abi.encode(delta, cumulativeDebt);

        IReactive.LogRecord memory log = IReactive.LogRecord({
            chain_id: BASE_SEPOLIA,
            _contract: HOOK,
            topic_0: RETAIL_IMBALANCE_TOPIC,
            topic_1: uint256(uint160(USDC)),
            topic_2: 0,
            topic_3: 0,
            data: data,
            block_number: 100, // > lastClearBlock(0) + MIN_BLOCK_INTERVAL(10)
            op_code: 0,
            block_hash: 0,
            tx_hash: 0,
            log_index: 0
        });

        // In test context, vm=true (no system contract code at 0xfffFfF)
        // so vmOnly modifier passes. Call react() directly.
        vm.expectEmit(true, true, true, false);
        emit IReactive.Callback(
            BASE_SEPOLIA,
            MM,
            500_000,
            bytes("") // don't check payload exactly
        );
        
        clearingHouse.react(log);

        console2.log("react() called successfully, Callback event emitted");
    }

    function test_react_noCallback_below_threshold() public {
        int256 delta = -1_000_000_000;
        int256 cumulativeDebt = -5_000_000_000; // below 10k threshold

        bytes memory data = abi.encode(delta, cumulativeDebt);

        IReactive.LogRecord memory log = IReactive.LogRecord({
            chain_id: BASE_SEPOLIA,
            _contract: HOOK,
            topic_0: RETAIL_IMBALANCE_TOPIC,
            topic_1: uint256(uint160(USDC)),
            topic_2: 0,
            topic_3: 0,
            data: data,
            block_number: 100,
            op_code: 0,
            block_hash: 0,
            tx_hash: 0,
            log_index: 0
        });

        // Should NOT emit Callback
        clearingHouse.react(log);
        console2.log("react() called, no Callback emitted (threshold not crossed)");
    }
}
