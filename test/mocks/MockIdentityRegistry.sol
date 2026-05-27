// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";
import {IConfidentialIdentityRegistry} from "../../src/interfaces/IConfidentialIdentityRegistry.sol";

/// @title MockIdentityRegistry
/// @notice Drop-in replacement for ConfidentialIdentityRegistry for local testing.
/// No FHE or async CoFHE — owner can directly set attestation and freeze state.
/// Implement IConfidentialIdentityRegistry so the hook never needs to change.
contract MockIdentityRegistry is IConfidentialIdentityRegistry, Ownable {
    // ── Storage ───────────────────────────────────────────────────────────────

    mapping(address => bool) private _attestationCache;
    mapping(address => bool) private _freezeCache;
    mapping(address => bytes) private _encryptedJurisdictionCode;

    // ── Constructor ───────────────────────────────────────────────────────────

    constructor(address initialOwner) Ownable(initialOwner) {}

    // ── Test helpers (owner-only, not on the real interface) ──────────────────

    /// @notice Directly set verified status for a test wallet.
    function setVerified(address account, bool verified) external onlyOwner {
        _attestationCache[account] = verified;
        emit AttestationFulfilled(account, verified);
    }

    /// @notice Batch-set verified status for multiple test wallets.
    function batchSetVerified(address[] calldata accounts, bool verified) external onlyOwner {
        for (uint256 i = 0; i < accounts.length; i++) {
            _attestationCache[accounts[i]] = verified;
            emit AttestationFulfilled(accounts[i], verified);
        }
    }

    // ── IConfidentialIdentityRegistry ─────────────────────────────────────────

    function requestAttestation(address institution) external override {
        emit AttestationRequested(institution);
        // In mock: immediately auto-fulfill as unverified (owner must call setVerified)
    }

    function fulfillAttestation(address institution, bool verified) external override onlyOwner {
        _attestationCache[institution] = verified;
        emit AttestationFulfilled(institution, verified);
    }

    function setFreezeStatus(address institution, bool frozen) external override onlyOwner {
        _freezeCache[institution] = frozen;
        emit FreezeStatusUpdated(institution, frozen);
    }

    function attestationCache(address account) external view override returns (bool) {
        return _attestationCache[account];
    }

    function freezeCache(address account) external view override returns (bool) {
        return _freezeCache[account];
    }

    function getEncryptedJurisdictionCode(address account) external view override returns (bytes memory) {
        return _encryptedJurisdictionCode[account];
    }

    function requestAuditDecryption(
        address, /*institution*/
        uint256, /*startBlock*/
        uint256, /*endBlock*/
        bytes calldata /*eip712Sig*/
    ) external pure override {
        // No-op in mock — audit decryption requires the real CoFHE network
    }
}
