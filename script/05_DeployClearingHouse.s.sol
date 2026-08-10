// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {SentinelClearingHouse} from "../src/reactive/SentinelClearingHouse.sol";

contract DeployClearingHouse is Script {
    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address hookAddress = vm.envAddress("BASE_SEPOLIA_HOOK_ADDRESS");
        address whitelistedMM = vm.envAddress("MARKET_MAKER_CONTRACT_ADDRESS");
        address usdcToken = vm.envAddress("MOCK_USDC_ADDRESS");
        address wethToken = vm.envAddress("MOCK_WETH_ADDRESS");
        
        // Base Sepolia chain ID is 84532
        uint256 originChainId = 84532;

        // Etch the system contract to empty bytes to force vm = true during dry run
        address systemContract = 0x0000000000000000000000000000000000fffFfF;
        vm.etch(systemContract, new bytes(0));

        vm.startBroadcast(deployerKey);

        SentinelClearingHouse clearingHouse = new SentinelClearingHouse(
            originChainId,
            hookAddress,
            whitelistedMM,
            usdcToken,
            wethToken
        );

        // Fund the Clearing House contract with 0.5 REACT to cover callback fees
        payable(address(clearingHouse)).transfer(0.5 ether);

        console2.log("SentinelClearingHouse deployed to Reactive Lasna Testnet at:", address(clearingHouse));

        vm.stopBroadcast();
    }
}
