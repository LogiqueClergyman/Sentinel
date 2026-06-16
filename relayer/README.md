# ──────────────────────────────────────────────────────────────────────────────
# Sentinel CoFHE Relayer — README
# ──────────────────────────────────────────────────────────────────────────────

## What this does

This Node.js relayer bridges the gap between your on-chain
`ConfidentialIdentityRegistry` and the Fhenix CoFHE coprocessor:

1. **Listens** for `AttestationRequested(address institution)` events on Base Sepolia
2. **Fetches** the sealed (FHE-encrypted) jurisdiction code from the registry
3. **Unseals** it using `cofhejs` — this is a genuine CoFHE call to the Fhenix network
4. **Validates** the plaintext jurisdiction code against a whitelist
5. **Calls** `fulfillAttestation(institution, verified)` back on-chain

The relayer wallet must match the `COFHE_CALLBACK_ADDRESS` set during deployment.

## Setup

```bash
cd relayer
npm install
```

## Required .env variables (in the root /Sentinel/.env)

After running Deploy.s.sol, add:
```
REGISTRY_ADDRESS=0x<your_deployed_registry_address>
```

The relayer reads from `../.env` automatically.

## Running

```bash
# From the relayer directory:
node index.js

# Or with auto-restart on file change (development):
node --watch index.js
```

## Adding jurisdiction codes

Edit the `VALID_JURISDICTION_CODES` set in `index.js` to match your compliance
requirements. Currently approved: USA (1), UK (44), Germany (49), Singapore (65), UAE (971).
