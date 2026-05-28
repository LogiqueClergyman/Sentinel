// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {LPFeeLibrary} from "@uniswap/v4-core/src/libraries/LPFeeLibrary.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {HookMiner} from "@uniswap/v4-periphery/src/utils/HookMiner.sol";

import {InstitutionalSentinelHook} from "../src/InstitutionalSentinelHook.sol";
import {ConfidentialIdentityRegistry} from "../src/ConfidentialIdentityRegistry.sol";

/// @notice Deploy script for Base Sepolia.
///
/// Required env vars:
///   PRIVATE_KEY             — deployer EOA
///   COFHE_CALLBACK_ADDRESS  — Fhenix CoFHE gateway that calls fulfillAttestation()
///   COMPLIANCE_OFFICER      — address allowed to freeze accounts
///   MARKET_MAKER_ADDRESS    — whitelisted MM for Path C clearing
///
/// Verify Base Sepolia PoolManager at https://docs.uniswap.org/contracts/v4/deployments
contract Deploy is Script {

    // ── Base Sepolia canonical addresses ──────────────────────────────────────
    // Update these from https://docs.uniswap.org/contracts/v4/deployments before running
    address constant POOL_MANAGER = 0x489b37C02c67E7F4803eE7DFf7f49511674F6449;

    // Token pair for the sentinel pool — replace with real addresses
    address constant TOKEN_A = 0x036CbD53842c5426634e7929541eC2318f3dCF7e; // USDC on Base Sepolia
    address constant TOKEN_B = 0x4200000000000000000000000000000000000006; // WETH on Base Sepolia

    uint160 constant SQRT_PRICE_1_1 = 79228162514264337593543950336;

    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address deployer    = vm.addr(deployerKey);
        address coprocessor = vm.envAddress("COFHE_CALLBACK_ADDRESS");
        address officer     = vm.envAddress("COMPLIANCE_OFFICER");
        address mm          = vm.envAddress("MARKET_MAKER_ADDRESS");

        vm.startBroadcast(deployerKey);

        // 1. Deploy ConfidentialIdentityRegistry
        ConfidentialIdentityRegistry registry = new ConfidentialIdentityRegistry(coprocessor, officer);
        console2.log("ConfidentialIdentityRegistry:", address(registry));

        // 2. Mine a valid hook address using HookMiner
        uint160 flags = uint160(
            Hooks.BEFORE_ADD_LIQUIDITY_FLAG
            | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG
            | Hooks.BEFORE_SWAP_FLAG
        );
        bytes memory hookConstructorArgs = abi.encode(POOL_MANAGER, address(registry), deployer);
        (address hookAddr, bytes32 salt) = HookMiner.find(
            deployer,
            flags,
            type(InstitutionalSentinelHook).creationCode,
            hookConstructorArgs
        );

        // 3. Deploy hook at the mined address
        InstitutionalSentinelHook hook = new InstitutionalSentinelHook{salt: salt}(
            IPoolManager(POOL_MANAGER),
            registry,
            deployer
        );
        require(address(hook) == hookAddr, "Hook address mismatch - re-mine");
        console2.log("InstitutionalSentinelHook:", address(hook));

        // 4. Configure hook parameters
        hook.setBaseFeeBps(30);          // 0.30% base fee for Tier 1 institutions
        hook.setCompliancePremiumBps(100); // +1.00% compliance premium for retail
        hook.setWhitelistedMM(mm, true);
        console2.log("Hook configured. MM whitelisted:", mm);

        // 5. Sort tokens and initialise pool
        (Currency currency0, Currency currency1) = TOKEN_A < TOKEN_B
            ? (Currency.wrap(TOKEN_A), Currency.wrap(TOKEN_B))
            : (Currency.wrap(TOKEN_B), Currency.wrap(TOKEN_A));

        PoolKey memory key = PoolKey({
            currency0:   currency0,
            currency1:   currency1,
            fee:         LPFeeLibrary.DYNAMIC_FEE_FLAG,
            tickSpacing: 60,
            hooks:       IHooks(address(hook))
        });
        IPoolManager(POOL_MANAGER).initialize(key, SQRT_PRICE_1_1);
        console2.log("Pool initialised.");

        vm.stopBroadcast();
        console2.log("=== Deployment complete ===");
    }
}
