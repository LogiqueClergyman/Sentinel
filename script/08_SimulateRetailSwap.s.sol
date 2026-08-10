// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {DemoRouter} from "../src/testing/DemoRouter.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {SwapParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {IERC20} from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

contract SimulateRetailSwap is Script {
    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);
        
        address usdcAddress = vm.envAddress("MOCK_USDC_ADDRESS");
        address wethAddress = vm.envAddress("MOCK_WETH_ADDRESS");
        address routerAddress = vm.envAddress("ROUTER_ADDRESS");
        address hookAddress = vm.envAddress("BASE_SEPOLIA_HOOK_ADDRESS");

        // 1. Generate a temporary retail swapper wallet key (non-verified)
        uint256 retailKey = uint256(keccak256(abi.encodePacked("SentinelRetailSwapperKey_Deterministic_v2")));
        address retailSwapper = vm.addr(retailKey);
        console2.log("Temporary Retail Swapper address:", retailSwapper);

        // 2. Deployer funds the retail swapper with gas ETH and USDC
        vm.startBroadcast(deployerKey);
        payable(retailSwapper).transfer(0.005 ether); // Fund gas
        
        // Transfer USDC to retail swapper
        IERC20(usdcAddress).transfer(retailSwapper, 10_000 * 10**6); // 10,000 USDC
        console2.log("Funded retail swapper with 0.005 ETH and 10,000 USDC");
        vm.stopBroadcast();

        // 3. Retail swapper approves router and executes swap (Path B / Retail path)
        vm.startBroadcast(retailKey);
        
        IERC20(usdcAddress).approve(routerAddress, type(uint256).max);
        
        PoolKey memory poolKey = PoolKey({
            currency0: Currency.wrap(usdcAddress < wethAddress ? usdcAddress : wethAddress),
            currency1: Currency.wrap(usdcAddress < wethAddress ? wethAddress : usdcAddress),
            fee: 8388608, // LPFeeLibrary.DYNAMIC_FEE_FLAG
            tickSpacing: 60,
            hooks: IHooks(hookAddress)
        });

        bool zeroForOne = usdcAddress < wethAddress; // USDC is token0 if its address is smaller
        
        // Let's swap 5,000 USDC to WETH
        uint256 amountToSwap = 5000 * 10**6;
        
        SwapParams memory params = SwapParams({
            zeroForOne: zeroForOne,
            amountSpecified: -int256(amountToSwap),
            sqrtPriceLimitX96: zeroForOne ? 4295128740 : 1461446703485210103287273052203988822378723970341
        });

        console2.log("Executing retail swap of 5000 USDC for WETH...");
        DemoRouter(routerAddress).swap(poolKey, params, "");
        console2.log("Swap completed successfully!");

        vm.stopBroadcast();
    }
}
