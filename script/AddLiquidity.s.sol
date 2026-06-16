// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {IPoolManager, ModifyLiquidityParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {DemoRouter} from "../src/testing/DemoRouter.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {TickMath} from "@uniswap/v4-core/src/libraries/TickMath.sol";
import {StateLibrary} from "@uniswap/v4-core/src/libraries/StateLibrary.sol";

interface IMockERC20 {
    function mint(address to, uint256 amount) external;
}

contract AddLiquidity is Script {
    using StateLibrary for IPoolManager;

    address constant POOL_MANAGER = 0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408;

    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);
        
        address tokenUSDC   = vm.envAddress("MOCK_USDC_ADDRESS");
        address tokenWETH   = vm.envAddress("MOCK_WETH_ADDRESS");
        address hookAddress = vm.envAddress("BASE_SEPOLIA_HOOK_ADDRESS");

        vm.startBroadcast(deployerKey);

        // Mint Mock tokens to deployer to ensure sufficient balance for liquidity
        IMockERC20(tokenUSDC).mint(deployer, 1_000_000 * 10**6);
        IMockERC20(tokenWETH).mint(deployer, 1_000 * 10**18);
        console2.log("Minted mock tokens to deployer:", deployer);

        // 1. Deploy DemoRouter
        DemoRouter router = new DemoRouter(IPoolManager(POOL_MANAGER));
        console2.log("DemoRouter deployed at:", address(router));

        // Sort currencies
        (Currency currency0, Currency currency1) = tokenUSDC < tokenWETH
            ? (Currency.wrap(tokenUSDC), Currency.wrap(tokenWETH))
            : (Currency.wrap(tokenWETH), Currency.wrap(tokenUSDC));

        PoolKey memory poolKey = PoolKey({
            currency0:   currency0,
            currency1:   currency1,
            fee:         LPFeeLibrary.DYNAMIC_FEE_FLAG,
            tickSpacing: 60,
            hooks:       IHooks(hookAddress)
        });

        // 2. Approve DemoRouter for unlimited spending of both tokens
        IERC20(tokenUSDC).approve(address(router), type(uint256).max);
        IERC20(tokenWETH).approve(address(router), type(uint256).max);
        console2.log("Approved DemoRouter for USDC and WETH");

        // 3. Add Liquidity
        // Fetch slot0 dynamically to center the tick range around the initial price
        (uint160 sqrtPriceX96,,,) = IPoolManager(POOL_MANAGER).getSlot0(poolKey.toId());
        int24 currentTick = TickMath.getTickAtSqrtPrice(sqrtPriceX96);
        
        int24 tickSpacing = 60;
        int24 tickLower = (currentTick / tickSpacing) * tickSpacing - 1200 * tickSpacing;
        int24 tickUpper = (currentTick / tickSpacing) * tickSpacing + 1200 * tickSpacing;

        console2.log("Current tick from slot0:", currentTick);
        console2.log("Adding liquidity in range lower:", tickLower);
        console2.log("Adding liquidity in range upper:", tickUpper);

        ModifyLiquidityParams memory params = ModifyLiquidityParams({
            tickLower: tickLower,
            tickUpper: tickUpper,
            liquidityDelta: 1.8 * 10**16, // Liquidity unit delta
            salt: bytes32(0)
        });

        console2.log("Adding liquidity to the pool...");
        router.addLiquidity(poolKey, params, new bytes(0));
        console2.log("Liquidity added successfully!");

        vm.stopBroadcast();
    }
}
