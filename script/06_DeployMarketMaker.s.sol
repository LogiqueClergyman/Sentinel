// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {SentinelMarketMaker} from "../src/SentinelMarketMaker.sol";

contract DeployMarketMaker is Script {
    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address usdcToken = vm.envAddress("MOCK_USDC_ADDRESS");
        address wethToken = vm.envAddress("MOCK_WETH_ADDRESS");
        address router = vm.envAddress("ROUTER_ADDRESS");
        address hookAddress = vm.envAddress("BASE_SEPOLIA_HOOK_ADDRESS");
        
        // Use CALLBACK_SENDER_ADDR if specified, otherwise default to the deployer wallet (for prototype testing)
        address callbackSender = vm.envOr("CALLBACK_SENDER_ADDR", vm.addr(deployerKey));
        address ownerAddress = vm.addr(deployerKey);

        vm.startBroadcast(deployerKey);

        SentinelMarketMaker marketMaker = new SentinelMarketMaker(
            usdcToken,
            wethToken,
            router,
            hookAddress,
            callbackSender,
            ownerAddress
        );

        console2.log("SentinelMarketMaker deployed to Base Sepolia at:", address(marketMaker));

        vm.stopBroadcast();
    }
}
