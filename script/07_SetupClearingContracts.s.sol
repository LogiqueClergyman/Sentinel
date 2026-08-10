// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {InstitutionalSentinelHook} from "../src/InstitutionalSentinelHook.sol";
import {SentinelMarketMaker} from "../src/SentinelMarketMaker.sol";

interface IMockToken {
    function mint(address to, uint256 amount) external;
}

contract SetupClearingContracts is Script {
    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address hookAddress = vm.envAddress("BASE_SEPOLIA_HOOK_ADDRESS");
        address usdcToken = vm.envAddress("MOCK_USDC_ADDRESS");
        address wethToken = vm.envAddress("MOCK_WETH_ADDRESS");
        
        address marketMakerAddress = vm.envAddress("MARKET_MAKER_CONTRACT_ADDRESS");
        address clearingHouseAddress = vm.envAddress("CLEARING_HOUSE_ADDRESS");

        vm.startBroadcast(deployerKey);

        // 1. Whitelist the Market Maker contract in the Hook
        InstitutionalSentinelHook hook = InstitutionalSentinelHook(hookAddress);
        hook.setWhitelistedMM(marketMakerAddress, true);
        console2.log("Whitelisted Market Maker contract in Hook:", marketMakerAddress);

        // 2. Fund the Market Maker contract with USDC and WETH
        // Mint/transfer some tokens to the MM contract
        IMockToken(usdcToken).mint(marketMakerAddress, 50_000 * 10**6); // 50,000 USDC
        IMockToken(wethToken).mint(marketMakerAddress, 10 * 10**18);   // 10 WETH
        console2.log("Funded Market Maker contract with USDC and WETH inventory.");

        // 3. Link the Clearing House contract in the Market Maker contract
        SentinelMarketMaker marketMaker = SentinelMarketMaker(payable(marketMakerAddress));
        marketMaker.setClearingHouse(clearingHouseAddress);
        console2.log("Linked Clearing House contract in Market Maker:", clearingHouseAddress);

        // 4. Authorize the Callback Proxy address on the Market Maker contract
        address callbackProxy = 0xa6eA49Ed671B8a4dfCDd34E36b7a75Ac79B8A5a6;
        marketMaker.authorizeSender(callbackProxy);
        console2.log("Authorized Callback Proxy on Market Maker:", callbackProxy);

        vm.stopBroadcast();
    }
}
