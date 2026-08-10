import { ethers } from "ethers";

const PRIVATE_KEY = "0x4bb393cc7acd5879d11141baf835fe7352ae7ae9980849e471571f489e7b4c7c";
const RPC_URL = "https://lasna-rpc.rnk.dev/";
const CLEARING_HOUSE = "0xDaA970bAeF7eFC34DEAb4BD4a3a8c53afa2471B8";
const USDC_TOKEN = "0x94E4eF5c4d2808b92eb934C384790E95623324F4";
const CUMULATIVE_DEBT = -10_000_000_000n; // int256 = -10000 USDC (6 decimals) - current on-chain value

const ABI = [
  "function manualTrigger(address tokenIn, int256 cumulativeDebt) external",
  "function owner() external view returns (address)"
];

async function main() {
  const provider = new ethers.JsonRpcProvider(RPC_URL);
  const wallet = new ethers.Wallet(PRIVATE_KEY, provider);

  console.log("Wallet address:", wallet.address);
  const balance = await provider.getBalance(wallet.address);
  console.log("Balance:", ethers.formatEther(balance), "lREACT");

  const contract = new ethers.Contract(CLEARING_HOUSE, ABI, wallet);
  const owner = await contract.owner();
  console.log("Contract owner:", owner);

  if (owner.toLowerCase() !== wallet.address.toLowerCase()) {
    console.error("ERROR: Wallet is not the owner!");
    process.exit(1);
  }

  console.log("\nSending manualTrigger...");
  console.log("  tokenIn:", USDC_TOKEN);
  console.log("  cumulativeDebt:", CUMULATIVE_DEBT.toString());

  const tx = await contract.manualTrigger(USDC_TOKEN, CUMULATIVE_DEBT, {
    gasLimit: 200_000n
  });

  console.log("\nTransaction hash:", tx.hash);
  console.log("Waiting for confirmation...");

  const receipt = await tx.wait(1);
  console.log("Confirmed in block:", receipt.blockNumber);
  console.log("Gas used:", receipt.gasUsed.toString());
  console.log("\nSuccess! Callback event emitted. Check Reactscan for routing to Base Sepolia.");
  console.log("https://lasna.reactscan.net/tx/" + tx.hash);
}

main().catch(console.error);
