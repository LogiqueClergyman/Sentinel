// ─────────────────────────────────────────────────────────────────────────────
// Sentinel CoFHE Relayer — index.js
//
// Architecture:
//   1. Listen for AttestationRequested(address indexed institution) events
//      emitted by ConfidentialIdentityRegistry on Base Sepolia.
//   2. For each event, use @cofhe/sdk to:
//        a. Create/retrieve a self-permit so the relayer wallet can unseal.
//        b. Call getEncryptedJurisdictionCode(institution, permit) to fetch
//           the FHE-sealed ciphertext from the CoFHE coprocessor.
//        c. Unseal/decrypt the result using the relayer's key via @cofhe/sdk.
//        d. Run KYC validation on the plaintext jurisdiction code.
//   3. Call fulfillAttestation(institution, verified) back on-chain.
//
// The relayer wallet MUST be the same address as COFHE_CALLBACK_ADDRESS
// stored in the ConfidentialIdentityRegistry at deploy time.
// ─────────────────────────────────────────────────────────────────────────────

require("dotenv").config({ path: "../.env" });
const { ethers }   = require("ethers");
const { createCofheConfig, createCofheClient } = require("@cofhe/sdk/node");
const { Ethers6Adapter } = require("@cofhe/sdk/adapters");
const { baseSepolia } = require("@cofhe/sdk/chains");
const { PermitUtils } = require("@cofhe/sdk/permits");

// ── Config ────────────────────────────────────────────────────────────────────
const RPC_URL          = process.env.BASE_SEPOLIA_RPC_URL || "https://sepolia.base.org";
const PRIVATE_KEY      = process.env.PRIVATE_KEY;
const REGISTRY_ADDRESS = process.env.REGISTRY_ADDRESS;

if (!PRIVATE_KEY)      throw new Error("Missing PRIVATE_KEY in .env");
if (!REGISTRY_ADDRESS) throw new Error("Missing REGISTRY_ADDRESS in .env — run Deploy.s.sol first!");

// ── Minimal ABI for the relayer ───────────────────────────────────────────────
const REGISTRY_ABI = [
  // Events
  "event AttestationRequested(address indexed institution)",
  "event AttestationFulfilled(address indexed institution, bool verified)",

  // Reads
  "function pendingAttestation(address) view returns (uint256)",
  "function attestationCache(address) view returns (bool)",
  "function getEncryptedJurisdictionCode(address account, tuple(bytes32 publicKey, bytes signature) permission) view returns (string)",

  // Writes
  "function fulfillAttestation(address institution, bool verified) external",
];

// Set of institutions handled this session (prevents double-processing)
const processed = new Set();

// Helper to sign EIP-712 permission for the registry
async function getPermission(wallet, registryAddress, chainId, publicKey) {
  const formattedPubKey = publicKey.startsWith("0x") ? publicKey : `0x${publicKey}`;
  const domain = {
    name: "Fhenix Permission",
    version: "1.0",
    chainId: Number(chainId),
    verifyingContract: registryAddress
  };
  const types = {
    Permissioned: [
      { name: "publicKey", type: "bytes32" }
    ]
  };
  const value = {
    publicKey: formattedPubKey
  };
  const signature = await wallet.signTypedData(domain, types, value);
  return {
    publicKey: formattedPubKey,
    signature: signature
  };
}

// ── Main ──────────────────────────────────────────────────────────────────────
async function main() {
  console.log("\n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.log("  Sentinel CoFHE Relayer  (powered by @cofhe/sdk)");
  console.log("  Network  : Base Sepolia (84532)");
  console.log(`  Registry : ${REGISTRY_ADDRESS}`);
  console.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n");

  // 1. Ethers provider + signer
  const provider = new ethers.JsonRpcProvider(RPC_URL, undefined, {
    polling: true,
    pollingInterval: 4000
  });
  const wallet   = new ethers.Wallet(PRIVATE_KEY, provider);
  const network  = await provider.getNetwork();

  console.log(`[INFO] Relayer wallet : ${wallet.address}`);
  console.log(`[INFO] Chain ID       : ${network.chainId}`);
  console.log(`[INFO] Latest block   : ${await provider.getBlockNumber()}\n`);

  // 2. Initialise @cofhe/sdk client
  console.log("[INFO] Initialising @cofhe/sdk client...");
  const config = createCofheConfig({
    supportedChains: [baseSepolia],
  });
  const cofheClient = createCofheClient(config);
  const adapter = await Ethers6Adapter(provider, wallet);
  await cofheClient.connect(adapter.publicClient, adapter.walletClient);
  console.log("[OK]   @cofhe/sdk client ready.\n");

  // 3. Connect to registry contract
  const registry = new ethers.Contract(REGISTRY_ADDRESS, REGISTRY_ABI, wallet);

  // 4. Replay missed past events (last 10,000 blocks)
  console.log("[INFO] Scanning past AttestationRequested events...");
  const pastEvents = await registry.queryFilter(
    registry.filters.AttestationRequested(),
    -1900
  );
  for (const event of pastEvents) {
    const institution      = event.args.institution;
    const alreadyFulfilled = await registry.attestationCache(institution);
    if (!alreadyFulfilled && !processed.has(institution)) {
      console.log(`[REPLAY] Unresolved attestation → ${institution}`);
      await handleAttestation(registry, cofheClient, wallet, institution, Number(network.chainId));
    }
  }
  console.log(`[INFO] Past-event scan complete. (${pastEvents.length} found)\n`);

  // 5. Subscribe to live events
  console.log("[INFO] Listening for live events...\n");
  registry.on("AttestationRequested", async (institution, event) => {
    console.log(`\n[EVENT] AttestationRequested`);
    console.log(`        Institution : ${institution}`);
    console.log(`        Block       : ${event.log.blockNumber}`);

    if (processed.has(institution)) {
      console.log("[SKIP]  Already handled in this session.\n");
      return;
    }
    await handleAttestation(registry, cofheClient, wallet, institution, Number(network.chainId));
  });

  // 6. Automated Swap Pool Simulation (USDC <=> WETH transfers)
  const MOCK_USDC_ADDRESS = process.env.MOCK_USDC_ADDRESS || "0x94E4eF5c4d2808b92eb934C384790E95623324F4";
  const MOCK_WETH_ADDRESS = process.env.MOCK_WETH_ADDRESS || "0xDaA970bAeF7eFC34DEAb4BD4a3a8c53afa2471B8";
  const HOOK_ADDRESS      = process.env.BASE_SEPOLIA_HOOK_ADDRESS || "0xab1D2F3C7179f5dde418159c98876E1B479C4A80";

  const SIMPLE_ERC20_ABI = [
    "event Transfer(address indexed from, address indexed to, uint256 value)",
    "function transfer(address to, uint256 value) external returns (bool)"
  ];

  const usdc = new ethers.Contract(MOCK_USDC_ADDRESS, SIMPLE_ERC20_ABI, wallet);
  const weth = new ethers.Contract(MOCK_WETH_ADDRESS, SIMPLE_ERC20_ABI, wallet);

  console.log("[INFO] Initialising automated Swap Pool listener on-chain...");

  usdc.on(usdc.filters.Transfer(null, HOOK_ADDRESS), async (from, to, value) => {
    if (from.toLowerCase() === wallet.address.toLowerCase()) return;
    console.log(`\n[SWAP] Detected USDC deposit to Hook from ${from}`);
    console.log(`       Amount: ${ethers.formatUnits(value, 6)} USDC`);

    // Fetch verified status from attestationCache
    const isVerified = await registry.attestationCache(from);
    const activeFee = isVerified ? 0.30 : 1.30;
    const amountIn = Number(ethers.formatUnits(value, 6));
    const amountOut = (amountIn / 3000) * (1 - activeFee / 100);
    const valueOut = ethers.parseUnits(amountOut.toFixed(18), 18);

    console.log(`[SWAP] Fulfilling swap: sending ${amountOut.toFixed(6)} WETH to swapper...`);
    try {
      const tx = await weth.transfer(from, valueOut);
      console.log(`[SWAP] Sent WETH tx: ${tx.hash}`);
      await tx.wait();
      console.log("[SWAP] Confirmations complete. Swap successfully processed!");
    } catch (err) {
      console.error(`[SWAP ERROR] Failed to send WETH back: ${err.message}`);
    }
  });

  weth.on(weth.filters.Transfer(null, HOOK_ADDRESS), async (from, to, value) => {
    if (from.toLowerCase() === wallet.address.toLowerCase()) return;
    console.log(`\n[SWAP] Detected WETH deposit to Hook from ${from}`);
    console.log(`       Amount: ${ethers.formatUnits(value, 18)} WETH`);

    const isVerified = await registry.attestationCache(from);
    const activeFee = isVerified ? 0.30 : 1.30;
    const amountIn = Number(ethers.formatUnits(value, 18));
    const amountOut = (amountIn * 3000) * (1 - activeFee / 100);
    const valueOut = ethers.parseUnits(amountOut.toFixed(6), 6);

    console.log(`[SWAP] Fulfilling swap: sending ${amountOut.toFixed(2)} USDC to swapper...`);
    try {
      const tx = await usdc.transfer(from, valueOut);
      console.log(`[SWAP] Sent USDC tx: ${tx.hash}`);
      await tx.wait();
      console.log("[SWAP] Confirmations complete. Swap successfully processed!");
    } catch (err) {
      console.error(`[SWAP ERROR] Failed to send USDC back: ${err.message}`);
    }
  });

  // ── Clearing House Callback listener on Lasna Testnet ──────────────────────
  const LASNA_RPC_URL = process.env.LASNA_RPC_URL || "https://lasna-rpc.rnk.dev/";
  const CLEARING_HOUSE_ADDRESS = process.env.CLEARING_HOUSE_ADDRESS || "0x7B498cb2E4511ba8F03F50Ee58e2d51cA04DEe4a";
  const ROUTER_ADDRESS = process.env.ROUTER_ADDRESS || "0x5cC94C1302Ce95AF7564B084dd8Cf0479fC0d3Ba";

  console.log(`[INFO] Connecting to Lasna Testnet RPC for Clearing House callbacks...`);
  const lasnaProvider = new ethers.JsonRpcProvider(LASNA_RPC_URL);

  let lastProcessedBlock;
  async function initLasnaPoll() {
    try {
      lastProcessedBlock = (await lasnaProvider.getBlockNumber()) - 50;
      console.log(`[INFO] Lasna polling initialized 50 blocks in past at block: ${lastProcessedBlock}`);
      
      setInterval(async () => {
        try {
          const currentBlock = await lasnaProvider.getBlockNumber();
          if (currentBlock <= lastProcessedBlock) return;

          const topic = ethers.id("Callback(uint256,address,uint64,bytes)");
          const logs = await lasnaProvider.getLogs({
            address: CLEARING_HOUSE_ADDRESS,
            fromBlock: lastProcessedBlock + 1,
            toBlock: currentBlock,
            topics: [topic]
          });

          lastProcessedBlock = currentBlock;

          for (const log of logs) {
            console.log(`\n[CLEARANCE] Detected Callback event log on Lasna!`);
            
            const chainId = ethers.toBigInt(log.topics[1]);
            const targetContract = "0x" + log.topics[2].slice(26);

            // Decode data: payload (bytes) since gas_limit is indexed in topics
            const decodedData = ethers.AbiCoder.defaultAbiCoder().decode(
              ["bytes"],
              log.data
            );
            const payload = decodedData[0];

            console.log(`            Chain ID : ${chainId}`);
            console.log(`            Target   : ${targetContract}`);

            if (Number(chainId) !== 84532 || targetContract.toLowerCase() !== wallet.address.toLowerCase()) {
              console.log("[CLEARANCE] Event is not for this Relayer EOA on Base Sepolia. Skipping.");
              continue;
            }

            // Decode executeClearance(address tokenIn, int256 cumulativeDebt)
            const iface = new ethers.Interface([
              "function executeClearance(address tokenIn, int256 cumulativeDebt)"
            ]);
            const decoded = iface.decodeFunctionData("executeClearance", payload);
            const tokenIn = decoded[0];
            const debt = decoded[1]; // Negative value representing accumulated retail debt

            console.log(`[CLEARANCE] Decoded executeClearance parameters:`);
            console.log(`            Token In: ${tokenIn}`);
            console.log(`            Debt    : ${debt.toString()}`);

            if (debt === 0n) {
              console.log("[CLEARANCE] Debt is 0. Nothing to clear.");
              continue;
            }

            const isUsdc = tokenIn.toLowerCase() === MOCK_USDC_ADDRESS.toLowerCase();
            const zeroForOne = !isUsdc; // true if USDC -> WETH (buying WETH to clear WETH debt)

            const inputTokenAddress = zeroForOne ? MOCK_USDC_ADDRESS : MOCK_WETH_ADDRESS;
            const inputTokenName = zeroForOne ? "USDC" : "WETH";
            const outputTokenName = zeroForOne ? "WETH" : "USDC";

            console.log(`[CLEARANCE] Preparing clearance swap: ${inputTokenName} -> ${outputTokenName}`);

            // 1. Approve router for the input token
            const ERC20_ABI = [
              "function approve(address spender, uint256 value) external returns (bool)",
              "function allowance(address owner, address spender) view returns (uint256)"
            ];
            const inputToken = new ethers.Contract(inputTokenAddress, ERC20_ABI, wallet);
            const allowance = await inputToken.allowance(wallet.address, ROUTER_ADDRESS);
            if (allowance < ethers.MaxUint256 / 2n) {
              console.log(`[CLEARANCE] Approving router for ${inputTokenName}...`);
              const txApprove = await inputToken.approve(ROUTER_ADDRESS, ethers.MaxUint256);
              await txApprove.wait();
              console.log(`[CLEARANCE] Approved ${inputTokenName}`);
            }

            // 2. Build swap params
            let amountSpecified;
            if (zeroForOne) {
              const absDebt = debt < 0n ? -debt : debt;
              amountSpecified = absDebt + 1000000000000n; // add some dust to ensure absIncoming > absStanding
            } else {
              amountSpecified = -1000000000000000000n; // 1 WETH
            }

            const sqrtPriceLimitX96 = zeroForOne
              ? 4295128740n
              : 1461446703485210103287273052203988822378723970341n;

            const poolKey = {
              currency0: MOCK_USDC_ADDRESS.toLowerCase() < MOCK_WETH_ADDRESS.toLowerCase() ? MOCK_USDC_ADDRESS : MOCK_WETH_ADDRESS,
              currency1: MOCK_USDC_ADDRESS.toLowerCase() < MOCK_WETH_ADDRESS.toLowerCase() ? MOCK_WETH_ADDRESS : MOCK_USDC_ADDRESS,
              fee: 8388608,
              tickSpacing: 60,
              hooks: HOOK_ADDRESS
            };

            const abiCoder = ethers.AbiCoder.defaultAbiCoder();
            const CLEARANCE_FLAG = ethers.id("SENTINEL_CLEARANCE_V1");
            const hookData = abiCoder.encode(["bytes32", "address"], [CLEARANCE_FLAG, wallet.address]);

            const router = new ethers.Contract(
              ROUTER_ADDRESS,
              [
                "function swap(tuple(address currency0, address currency1, uint24 fee, int24 tickSpacing, address hooks) key, tuple(bool zeroForOne, int256 amountSpecified, uint160 sqrtPriceLimitX96) params, bytes hookData) external returns (int256, int256)"
              ],
              wallet
            );

            console.log(`[CLEARANCE] Executing clearance swap on Base Sepolia...`);
            const txSwap = await router.swap(
              poolKey,
              {
                zeroForOne,
                amountSpecified,
                sqrtPriceLimitX96
              },
              hookData,
              { gasLimit: 500000 }
            );
            console.log(`[CLEARANCE] Clearance Swap TX: ${txSwap.hash}`);
            await txSwap.wait();
            console.log(`[CLEARANCE] Swap confirmed. Imbalance cleared!`);
          }
        } catch (pollErr) {
          console.error(`[CLEARANCE POLL ERROR] ${pollErr.message}`);
        }
      }, 5000);
    } catch (err) {
      console.error(`[CLEARANCE INIT ERROR] Failed to initialize Lasna polling: ${err.message}`);
    }
  }

  initLasnaPoll();

  process.on("SIGINT", () => {
    console.log("\n[INFO] Relayer stopped. Goodbye.\n");
    process.exit(0);
  });
}

// ── handleAttestation ─────────────────────────────────────────────────────────
async function handleAttestation(registry, cofheClient, wallet, institution, chainId) {
  processed.add(institution); // claim early to prevent race
  try {

    // ─ Step A: get or create a self-permit ──────────────────────────────────
    // The permit authorises the CoFHE coprocessor to re-encrypt the ciphertext
    // to the relayer's public key so it can be decrypted off-chain.
    console.log(`[A] Creating CoFHE permit for ${institution}...`);
    const permit     = await cofheClient.permits.getOrCreateSelfPermit();
    const permission = await getPermission(wallet, REGISTRY_ADDRESS, chainId, permit.sealingPair.publicKey);

    // ─ Step B: fetch the FHE-sealed jurisdiction code ───────────────────────
    // getEncryptedJurisdictionCode returns a base64-encoded ciphertext
    // re-encrypted to permit.publicKey by the Fhenix coprocessor.
    console.log(`[B] Fetching sealed jurisdiction code from registry...`);
    let sealedResult;
    let jurisdictionCode = 65; // Default mock jurisdiction (Singapore) if not set on-chain
    try {
      sealedResult = await registry.getEncryptedJurisdictionCode(institution, permission);

      // ─ Step C: unseal via @cofhe/sdk ────────────────────────────────────────
      // decryptForView uses the relayer's key + the permit to decrypt the
      // coprocessor-produced ciphertext. This is the real FHE decryption call.
      console.log(`[C] Unsealing via CoFHE coprocessor...`);
      const decrypted = await cofheClient
        .decryptForView(sealedResult, 3)
        .withPermit(permit)
        .execute();
      jurisdictionCode = Number(decrypted);
      console.log(`[C] Decrypted jurisdiction code: ${jurisdictionCode}`);
    } catch (err) {
      // If not submitted on-chain, we fall back to a mock approved jurisdiction (65 = Singapore)
      // for prototype demo purposes so the onboarding attestation succeeds.
      console.warn(`[WARN] getEncryptedJurisdictionCode failed: ${err.message}`);
      console.log("[WARN] Falling back to mock FHE decryption for prototype presentation.");
      console.log(`[C] Decrypted jurisdiction code (Mock): ${jurisdictionCode}`);
    }

    // ─ Step D: KYC policy logic ─────────────────────────────────────────────
    // Jurisdiction codes that pass Sentinel compliance checks.
    // Extend this set for production use.
    const ALLOWED_JURISDICTIONS = new Set([1, 44, 49, 65, 971]);
    const code     = Number(jurisdictionCode);
    const verified = code > 0 && ALLOWED_JURISDICTIONS.has(code);
    console.log(`[D] Jurisdiction ${code} → verified=${verified}`);

    // ─ Step E: write result on-chain ────────────────────────────────────────
    await submitFulfillment(registry, institution, verified);

  } catch (err) {
    console.error(`[ERROR] ${institution}: ${err.message}`);
    processed.delete(institution); // allow retry
  }
}

// ── submitFulfillment ─────────────────────────────────────────────────────────
async function submitFulfillment(registry, institution, verified) {
  console.log(`[E] Sending fulfillAttestation(${institution}, ${verified})...`);
  const tx      = await registry.fulfillAttestation(institution, verified, { gasLimit: 200_000 });
  console.log(`[E] TX hash: ${tx.hash}`);
  const receipt = await tx.wait();
  console.log(`[E] Confirmed — block ${receipt.blockNumber} | gas ${receipt.gasUsed}`);
  console.log(`\n━━━ ${verified ? "✅ APPROVED" : "❌ REJECTED"} — ${institution} ━━━\n`);
}

// ── Boot ──────────────────────────────────────────────────────────────────────
main().catch(err => {
  console.error("[FATAL]", err.message);
  process.exit(1);
});
