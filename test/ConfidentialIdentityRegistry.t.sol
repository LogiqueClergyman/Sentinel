// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import "forge-std/Test.sol";
import {ConfidentialIdentityRegistry} from "../src/ConfidentialIdentityRegistry.sol";
import {IConfidentialIdentityRegistry} from "../src/interfaces/IConfidentialIdentityRegistry.sol";
import {MockFheOps} from "fhenix-contracts/contracts/utils/debug/MockFheOps.sol";

/// @notice Tests for ConfidentialIdentityRegistry.
///
/// FHE environment note: The CoFHE precompile lives at address(128) on Fhenix nodes.
/// In forge tests it doesn't exist, so we etch MockFheOps into that address to
/// allow FHE.asEbool / FHE.asEuint16 calls to succeed without reverting.
contract ConfidentialIdentityRegistryTest is Test {
    ConfidentialIdentityRegistry registry;

    address internal coprocessorCallback;
    address internal complianceOfficer;
    address internal institution;
    address internal auditor;

    uint256 internal institutionPrivKey;

    function setUp() public {
        // Deploy MockFheOps at the CoFHE precompile address so FHE.* calls succeed
        vm.etch(address(128), type(MockFheOps).runtimeCode);

        coprocessorCallback = makeAddr("coprocessorCallback");
        complianceOfficer   = makeAddr("complianceOfficer");
        auditor             = makeAddr("auditor");

        // institution key is needed for EIP-712 signing tests
        (institution, institutionPrivKey) = makeAddrAndKey("institution");

        registry = new ConfidentialIdentityRegistry(coprocessorCallback, complianceOfficer);
    }

    // ── fulfillAttestation ────────────────────────────────────────────────────

    function test_FulfillAttestation_UpdatesCache() public {
        vm.prank(coprocessorCallback);
        registry.fulfillAttestation(institution, true);

        assertTrue(registry.attestationCache(institution), "Cache should be true");
        assertFalse(registry.freezeCache(institution),     "Freeze should reset to false");
    }

    function test_FulfillAttestation_OnlyCoprocessor() public {
        vm.prank(institution);
        vm.expectRevert("Only coprocessor");
        registry.fulfillAttestation(institution, true);
    }

    function test_FulfillAttestation_CanRevoke() public {
        vm.prank(coprocessorCallback);
        registry.fulfillAttestation(institution, true);

        vm.prank(coprocessorCallback);
        registry.fulfillAttestation(institution, false);

        assertFalse(registry.attestationCache(institution), "Cache should now be false");
    }

    // ── setFreezeStatus ───────────────────────────────────────────────────────

    function test_SetFreezeStatus_UpdatesCache() public {
        vm.prank(complianceOfficer);
        registry.setFreezeStatus(institution, true);

        assertTrue(registry.freezeCache(institution), "Freeze cache should be true");
    }

    function test_SetFreezeStatus_OnlyOfficer() public {
        vm.prank(institution);
        vm.expectRevert("Only officer");
        registry.setFreezeStatus(institution, true);
    }

    function test_SetFreezeStatus_CanUnfreeze() public {
        vm.startPrank(complianceOfficer);
        registry.setFreezeStatus(institution, true);
        registry.setFreezeStatus(institution, false);
        vm.stopPrank();

        assertFalse(registry.freezeCache(institution), "Should be unfrozen");
    }

    // ── requestAttestation ────────────────────────────────────────────────────

    function test_RequestAttestation_EmitsEvent() public {
        vm.expectEmit(true, false, false, false);
        emit IConfidentialIdentityRegistry.AttestationRequested(institution);

        registry.requestAttestation(institution);
    }

    function test_RequestAttestation_SetsPendingBlock() public {
        registry.requestAttestation(institution);
        assertEq(registry.pendingAttestation(institution), block.number);
    }

    // ── requestAuditDecryption ────────────────────────────────────────────────

    function _buildAuditSig(
        address _institution,
        address _auditor,
        uint256 startBlock,
        uint256 endBlock,
        uint256 privKey
    ) internal pure returns (bytes memory) {
        bytes32 domainSeparator = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId)"),
                keccak256(bytes("SentinelAudit")),
                keccak256(bytes("1")),
                uint256(84532)
            )
        );
        bytes32 structHash = keccak256(
            abi.encode(
                keccak256("AuditPermit(address institution,address auditor,uint256 startBlock,uint256 endBlock)"),
                _institution,
                _auditor,
                startBlock,
                endBlock
            )
        );
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", domainSeparator, structHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(privKey, digest);
        return abi.encodePacked(r, s, v);
    }

    function test_AuditDecryption_ValidSig() public {
        uint256 startBlock = 100;
        uint256 endBlock   = 200;

        bytes memory sig = _buildAuditSig(institution, auditor, startBlock, endBlock, institutionPrivKey);

        vm.expectEmit(true, true, false, true);
        emit ConfidentialIdentityRegistry.AuditDecryptionRequested(institution, auditor, startBlock, endBlock);

        vm.prank(auditor);
        registry.requestAuditDecryption(institution, startBlock, endBlock, sig);
    }

    function test_AuditDecryption_InvalidSig_Reverts() public {
        // Build a sig for `auditor`, but submit it from a different address (randomMuggle)
        bytes memory sig = _buildAuditSig(institution, auditor, 100, 200, institutionPrivKey);

        address randomMuggle = makeAddr("randomMuggle");
        vm.prank(randomMuggle);
        vm.expectRevert("Invalid signature");
        // randomMuggle is msg.sender — contract uses msg.sender as auditor in structHash,
        // so the recovered signer won't match `institution`
        registry.requestAuditDecryption(institution, 100, 200, sig);
    }
}
