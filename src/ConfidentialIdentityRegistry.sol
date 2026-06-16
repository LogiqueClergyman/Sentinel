// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

// ─────────────────────────────────────────────────────────────────────────────
// ConfidentialIdentityRegistry.sol
//
// Two-phase compliance registry:
//   Phase 1 (onboarding): institutions submit encrypted identity; the CoFHE
//   coprocessor evaluates it off-chain and calls fulfillAttestation() back.
//
//   Phase 2 (hot-path): InstitutionalSentinelHook reads the synchronous
//   attestationCache / freezeCache booleans — never touching FHE in the swap path.
//
// Encrypted state is stored as CoFHE ciphertext handles (uint256 wrapped types).
// Do NOT call FHE.decrypt() in any synchronous hook callback.
// ─────────────────────────────────────────────────────────────────────────────

import {IConfidentialIdentityRegistry} from "./interfaces/IConfidentialIdentityRegistry.sol";
import {FHE, ebool, euint16, inEbool, inEuint16} from "fhenix-contracts/contracts/FHE.sol";
import {Permissioned, Permission} from "fhenix-contracts/contracts/access/Permissioned.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";

contract ConfidentialIdentityRegistry is IConfidentialIdentityRegistry, Permissioned {

    // ── Encrypted Layer (CoFHE-protected) ────────────────────────────────────
    // Opaque ciphertext handles. Not readable as plaintext without threshold
    // decryption consensus from the CoFHE network.
    mapping(address => ebool)   internal _isVerifiedInstitution;
    mapping(address => ebool)   internal _isFrozen;
    mapping(address => euint16) internal _encryptedJurisdictionCode;

    // Pending attestation request marker: institution => block.number of request
    mapping(address => uint256) public pendingAttestation;

    // ── Synchronous Attestation Cache (O(1) hot-path reads) ──────────────────
    // Written ONLY by fulfillAttestation() after async CoFHE evaluation.
    // Read by InstitutionalSentinelHook.beforeSwap() — must stay FHE-free.
    mapping(address => bool) public override attestationCache;
    mapping(address => bool) public override freezeCache;

    // ── Access Control ───────────────────────────────────────────────────────
    /// @notice Only this address may call fulfillAttestation() and storeEncryptedIdentity()
    address public immutable coprocessorCallback;
    /// @notice Only this address may call setFreezeStatus()
    address public immutable complianceOfficer;

    // ── Additional Events ────────────────────────────────────────────────────
    event AuditDecryptionRequested(
        address indexed institution,
        address indexed auditor,
        uint256 startBlock,
        uint256 endBlock
    );

    // EIP-712 type hash for audit permit signatures
    bytes32 private constant AUDIT_PERMIT_TYPEHASH = keccak256(
        "AuditPermit(address institution,address auditor,uint256 startBlock,uint256 endBlock)"
    );
    bytes32 private constant DOMAIN_SEPARATOR = keccak256(
        abi.encode(
            keccak256("EIP712Domain(string name,string version,uint256 chainId)"),
            keccak256(bytes("SentinelAudit")),
            keccak256(bytes("1")),
            uint256(84532) // Base Sepolia chain ID
        )
    );

    // ── Constructor ──────────────────────────────────────────────────────────

    constructor(address _coprocessorCallback, address _complianceOfficer) {
        coprocessorCallback = _coprocessorCallback;
        complianceOfficer   = _complianceOfficer;
    }

    // ── Phase 1: Onboarding ──────────────────────────────────────────────────

    /// @notice Callable by anyone. Signals the CoFHE network to begin KYC evaluation.
    ///         The coprocessor listens for AttestationRequested events off-chain and
    ///         calls fulfillAttestation() in a subsequent transaction.
    ///         Do NOT call FHE.decrypt() here — this must remain synchronous.
    function requestAttestation(address institution) external override {
        pendingAttestation[institution] = block.number;
        emit AttestationRequested(institution);
    }

    /// @notice Called by the CoFHE coprocessor after async KYC evaluation.
    ///         This is the ONLY function that may write to attestationCache.
    function fulfillAttestation(address institution, bool verified) external override {
        require(msg.sender == coprocessorCallback, "Only coprocessor");
        pendingAttestation[institution] = 0;
        attestationCache[institution] = verified;
        freezeCache[institution]      = false; // reset freeze on re-attestation
        emit AttestationFulfilled(institution, verified);
    }

    /// @notice Store encrypted ciphertexts submitted during onboarding.
    ///         The CoFHE coprocessor evaluates these to produce the attestation result.
    function storeEncryptedIdentity(
        address institution,
        inEbool   calldata encryptedIsVerified,
        inEuint16 calldata encryptedJurisdiction
    ) external {
        require(msg.sender == coprocessorCallback, "Only coprocessor");
        _isVerifiedInstitution[institution]  = FHE.asEbool(encryptedIsVerified);
        _encryptedJurisdictionCode[institution] = FHE.asEuint16(encryptedJurisdiction);
    }

    // ── Compliance Controls ──────────────────────────────────────────────────

    /// @notice Immediately freeze or unfreeze an institution's trading access.
    ///         Writes to freezeCache (synchronous hot-path) and syncs encrypted state.
    function setFreezeStatus(address institution, bool frozen) external override {
        require(msg.sender == complianceOfficer, "Only officer");
        freezeCache[institution] = frozen;
        emit FreezeStatusUpdated(institution, frozen);

        // Keep encrypted state in sync for FHE-side audit trails
        if (frozen) {
            _isFrozen[institution] = FHE.asEbool(true);
        } else {
            _isFrozen[institution] = FHE.asEbool(false);
        }
    }

    // ── Phase 2: Encrypted Reads (sealed, institution-only) ──────────────────

    /// @notice Returns raw ciphertext bytes for the jurisdiction code.
    ///         Required by IConfidentialIdentityRegistry interface.
    function getEncryptedJurisdictionCode(address /*account*/) external pure override returns (bytes memory) {
        revert("Use getEncryptedJurisdictionCode(address,Permission) for sealed read");
    }

    /// @notice Returns a re-encrypted (sealed) jurisdiction code readable only by
    ///         the holder of `permission.publicKey`. Uses Fhenix's sealoutput pattern.
    function getEncryptedJurisdictionCode(
        address account,
        Permission memory permission
    ) external view onlyPermitted(permission, account) returns (string memory) {
        return FHE.sealoutput(_encryptedJurisdictionCode[account], permission.publicKey);
    }

    // ── Audit Flow ───────────────────────────────────────────────────────────

    /// @notice Institution self-signs an EIP-712 permit authorising `msg.sender` (auditor)
    ///         to request decrypted audit logs for a given block range.
    ///         The CoFHE network picks up AuditDecryptionRequested and delivers plaintext
    ///         logs to the auditor out-of-band.
    function requestAuditDecryption(
        address institution,
        uint256 startBlock,
        uint256 endBlock,
        bytes calldata eip712Sig
    ) external override {
        bytes32 structHash = keccak256(abi.encode(
            AUDIT_PERMIT_TYPEHASH,
            institution,
            msg.sender, // auditor
            startBlock,
            endBlock
        ));

        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR, structHash));
        address signer = ECDSA.recover(digest, eip712Sig);
        require(signer == institution, "Invalid signature");

        emit AuditDecryptionRequested(institution, msg.sender, startBlock, endBlock);
    }
}
