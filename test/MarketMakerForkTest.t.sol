// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test, console2} from "forge-std/Test.sol";
import {SentinelMarketMaker} from "../src/SentinelMarketMaker.sol";
import {InstitutionalSentinelHook} from "../src/InstitutionalSentinelHook.sol";
import {IERC20} from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

contract MarketMakerForkTest is Test {
    address constant OLD_MM = 0xA9c120d51E285BA43D5eA2F79A157a88349778E0;
    address constant PROXY = 0xa6eA49Ed671B8a4dfCDd34E36b7a75Ac79B8A5a6;
    address constant CH = 0xDaA970bAeF7eFC34DEAb4BD4a3a8c53afa2471B8;
    address constant USDC = 0x94E4eF5c4d2808b92eb934C384790E95623324F4;
    address constant WETH = 0xDaA970bAeF7eFC34DEAb4BD4a3a8c53afa2471B8;
    address constant ROUTER = 0x5cC94C1302Ce95AF7564B084dd8Cf0479fC0d3Ba;
    address constant HOOK = 0xCe164683BC8FBd6F2bc451bE5622B2533926ca80;
    address constant HOOK_OWNER = 0xf4d9b2376aF87234FdC30F55c55703048B30E672;

    SentinelMarketMaker newMM;

    function setUp() public {
        vm.createSelectFork(vm.envOr("BASE_SEPOLIA_RPC_URL", string("https://sepolia.base.org")));

        // Deploy local version of SentinelMarketMaker
        newMM = new SentinelMarketMaker(
            USDC,
            WETH,
            ROUTER,
            HOOK,
            PROXY,
            address(this)
        );

        // Configure new MM
        newMM.setClearingHouse(CH);
        newMM.authorizeSender(PROXY);

        // Whitelist new MM in Hook
        vm.prank(HOOK_OWNER);
        InstitutionalSentinelHook(HOOK).setWhitelistedMM(address(newMM), true);

        // Fund new MM by transferring from old MM
        uint256 usdcBal = IERC20(USDC).balanceOf(OLD_MM);
        uint256 wethBal = IERC20(WETH).balanceOf(OLD_MM);

        vm.startPrank(OLD_MM);
        IERC20(USDC).transfer(address(newMM), usdcBal);
        IERC20(WETH).transfer(address(newMM), wethBal);
        vm.stopPrank();
    }

    function test_simulated_clearance_with_local_contract() public {
        // Prank as Callback Proxy calling new MM
        vm.startPrank(PROXY);

        console2.log("Simulating executeClearance call on new MM...");
        newMM.executeClearance(
            CH,
            USDC,
            -5_000_000_000 // -5000 USDC debt
        );

        console2.log("Simulated clearance call on new MM succeeded!");
        vm.stopPrank();

        // Check if debt was cleared in the hook
        int256 remainingDebt = InstitutionalSentinelHook(HOOK).retailDebtLedger(USDC);
        console2.log("Remaining debt on Hook:", remainingDebt);
        assertEq(remainingDebt, 0, "USDC debt should be cleared to 0");
    }
}
