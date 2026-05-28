// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {ConfidentialIdentityRegistry} from "../src/ConfidentialIdentityRegistry.sol";

/// @notice Convenience script for onboarding an institution.
///
/// Required env vars:
///   PRIVATE_KEY           — must be the coprocessorCallback address for LOCAL_DEV=true,
///                           or any address for production (just triggers the event)
///   REGISTRY_ADDRESS      — deployed ConfidentialIdentityRegistry
///   INSTITUTION_ADDRESS   — address to attest
///
/// Optional:
///   LOCAL_DEV=true        — also calls fulfillAttestation() directly (sandbox only)
contract Attest is Script {
    function run() external {
        uint256 deployerKey     = vm.envUint("PRIVATE_KEY");
        address registryAddr    = vm.envAddress("REGISTRY_ADDRESS");
        address institution     = vm.envAddress("INSTITUTION_ADDRESS");
        bool    localDev        = vm.envOr("LOCAL_DEV", false);

        ConfidentialIdentityRegistry registry = ConfidentialIdentityRegistry(registryAddr);

        vm.startBroadcast(deployerKey);

        // Step 1: Emit AttestationRequested — CoFHE network picks this up in production
        registry.requestAttestation(institution);
        console2.log("Attestation requested for:", institution);

        if (localDev) {
            // Step 2 (sandbox only): simulate the coprocessor callback directly.
            // Requires the broadcaster to be the coprocessorCallback address.
            registry.fulfillAttestation(institution, true);
            console2.log("Attestation fulfilled (LOCAL_DEV mode) for:", institution);
        } else {
            console2.log("Awaiting CoFHE coprocessor fulfillAttestation() callback...");
        }

        vm.stopBroadcast();
    }
}
