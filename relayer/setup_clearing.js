const { ethers } = require("ethers");
require("dotenv").config({ path: "../.env" });

const PRIVATE_KEY = process.env.PRIVATE_KEY;
const HOOK_ADDRESS = process.env.BASE_SEPOLIA_HOOK_ADDRESS;
const USDC_ADDRESS = process.env.MOCK_USDC_ADDRESS;
const WETH_ADDRESS = process.env.MOCK_WETH_ADDRESS;
const MM_CONTRACT_ADDRESS = process.env.MARKET_MAKER_CONTRACT_ADDRESS;
const CLEARING_HOUSE_ADDRESS = process.env.CLEARING_HOUSE_ADDRESS;
const RPC_URL = process.env.BASE_SEPOLIA_RPC_URL || "https://sepolia.base.org";

async function main() {
  console.log("Starting Clearing Setup via ethers...");
  const provider = new ethers.JsonRpcProvider(RPC_URL);
  const wallet = new ethers.Wallet(PRIVATE_KEY, provider);

  console.log("Wallet address:", wallet.address);
  
  // 1. Whitelist the Market Maker contract in the Hook
  const hook = new ethers.Contract(
    HOOK_ADDRESS,
    ["function setWhitelistedMM(address mm, bool whitelisted) external"],
    wallet
  );
  console.log("1. Whitelisting MM contract in Hook...");
  const tx1 = await hook.setWhitelistedMM(MM_CONTRACT_ADDRESS, true);
  console.log("Whitelisting TX:", tx1.hash);
  await tx1.wait();
  console.log("Whitelisting confirmed!");

  // 2. Fund the Market Maker contract with USDC and WETH
  const tokenAbi = ["function mint(address to, uint256 amount) external"];
  const usdc = new ethers.Contract(USDC_ADDRESS, tokenAbi, wallet);
  const weth = new ethers.Contract(WETH_ADDRESS, tokenAbi, wallet);

  console.log("2. Funding MM contract with USDC (50k)...");
  const tx2 = await usdc.mint(MM_CONTRACT_ADDRESS, 50000n * 10n**6n);
  console.log("USDC Mint TX:", tx2.hash);
  await tx2.wait();

  console.log("Funding MM contract with WETH (10)...");
  const tx3 = await weth.mint(MM_CONTRACT_ADDRESS, 10n * 10n**18n);
  console.log("WETH Mint TX:", tx3.hash);
  await tx3.wait();
  console.log("Funding confirmed!");

  // 3. Link Clearing House in Market Maker contract
  const mm = new ethers.Contract(
    MM_CONTRACT_ADDRESS,
    ["function setClearingHouse(address _clearingHouse) external"],
    wallet
  );
  console.log("3. Linking Clearing House in MM contract...");
  const tx4 = await mm.setClearingHouse(CLEARING_HOUSE_ADDRESS);
  console.log("Linking TX:", tx4.hash);
  await tx4.wait();
  console.log("Linking confirmed! Setup complete!");
}

main().catch(err => {
  console.error("Execution failed:", err);
});
