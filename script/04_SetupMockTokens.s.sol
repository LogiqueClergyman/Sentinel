// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {ERC20} from "solmate/src/tokens/ERC20.sol";

contract MockERC20 is ERC20 {
    constructor(string memory name, string memory symbol, uint8 decimals) ERC20(name, symbol, decimals) {}

    function mint(address to, uint256 amount) public {
        _mint(to, amount);
    }
}

contract SetupMockTokens is Script {
    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);

        vm.startBroadcast(deployerKey);

        MockERC20 mockUSDC = new MockERC20("Mock USDC", "mUSDC", 6);
        MockERC20 mockWETH = new MockERC20("Mock WETH", "mWETH", 18);

        // Mint some initial balance to deployer for testing
        mockUSDC.mint(deployer, 1_000_000 * 10**6);
        mockWETH.mint(deployer, 1_000 * 10**18);

        console2.log("Mock USDC Address: ", address(mockUSDC));
        console2.log("Mock WETH Address: ", address(mockWETH));
        console2.log("Update MOCK_USDC_ADDRESS and MOCK_WETH_ADDRESS in your .env file!");

        vm.stopBroadcast();
    }
}
