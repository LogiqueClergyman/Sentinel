// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";

interface ISentinelClearingHouse {
    function manualTrigger(address tokenIn, int256 cumulativeDebt) external;
}

contract ManualTrigger is Script {
    function run() external {
        address clearingHouse = 0xDaA970bAeF7eFC34DEAb4BD4a3a8c53afa2471B8;
        address usdcToken = 0x94E4eF5c4d2808b92eb934C384790E95623324F4;
        int256 currentDebt = -5_000_000_000;

        // Uses the --private-key flag passed to forge script on the CLI
        vm.startBroadcast();
        ISentinelClearingHouse(clearingHouse).manualTrigger(usdcToken, currentDebt);
        console2.log("ManualTrigger sent to ClearingHouse:", clearingHouse);
        console2.log("Token:", usdcToken);
        console2.log("Debt:", currentDebt);
        vm.stopBroadcast();
    }
}
