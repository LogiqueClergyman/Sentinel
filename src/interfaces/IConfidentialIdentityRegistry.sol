// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title IConfidentialIdentityRegistry
/// @notice Interface for the two-phase compliance identity registry.
/// Underlying identity data is stored as Fhenix CoFHE encrypted types.
/// The attestation cache provides synchronous O(1) reads for the swap hot path.
interface IConfidentialIdentityRegistry {
    // ── Events ────────────────────────────────────────────────────────────────

    /// @notice Emitted when an institution requests a compliance attestation.
    event AttestationRequested(address indexed institution);

    /// @notice Emitted when the CoFHE coprocessor writes the verdict to cache.
    event AttestationFulfilled(address indexed institution, bool verified);

    /// @notice Emitted when a compliance officer updates a freeze flag.
    event FreezeStatusUpdated(address indexed institution, bool frozen);

    // ── Phase 1: Onboarding ───────────────────────────────────────────────────

    /// @notice Institution or admin triggers a one-time attestation request.
    /// Emits AttestationRequested. CoFHE coprocessor processes asynchronously
    /// and calls back via fulfillAttestation().
    function requestAttestation(address institution) external;

    /// @notice Called exclusively by the CoFHE coprocessor callback after
    /// evaluating the institution's encrypted identity data off-chain.
    /// Writes the plaintext verdict to attestationCache and freezeCache.
    function fulfillAttestation(address institution, bool verified) external;

    /// @notice Compliance officer updates the freeze status of an institution.
    /// Can be called to freeze/unfreeze without re-running full attestation.
    function setFreezeStatus(address institution, bool frozen) external;

    // ── Phase 2: Hot-path reads (called by hook in beforeSwap) ───────────────

    /// @notice Returns the pre-computed verified status from the attestation cache.
    /// O(1) SLOAD. No FHE computation. Safe to call inside beforeSwap.
    function attestationCache(address account) external view returns (bool);

    /// @notice Returns the pre-computed freeze status from the freeze cache.
    /// O(1) SLOAD. No FHE computation. Safe to call inside beforeRemoveLiquidity.
    function freezeCache(address account) external view returns (bool);

    // ── Encrypted data reads (for compliance officers / auditors only) ────────

    /// @notice Returns the encrypted jurisdiction code ciphertext.
    /// Readable by public callers only as opaque bytes; requires threshold
    /// decryption via the CoFHE network to obtain the plaintext.
    function getEncryptedJurisdictionCode(address account) external view returns (bytes memory);

    // ── Audit flow ────────────────────────────────────────────────────────────

    /// @notice Initiates a scoped threshold decryption session for a regulatory auditor.
    /// The institution must sign an EIP-712 permit defining the audit scope.
    /// The CoFHE network decrypts only the requested audit trail range.
    function requestAuditDecryption(
        address institution,
        uint256 startBlock,
        uint256 endBlock,
        bytes calldata eip712Sig
    ) external;
}
