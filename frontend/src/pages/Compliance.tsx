import { useState } from 'react';
import { ShieldAlert, Zap, AlertTriangle, ShieldCheck, Loader2 } from 'lucide-react';
import { useAccount, useReadContract, useWriteContract, useWaitForTransactionReceipt, useSwitchChain } from 'wagmi';
import { formatUnits, formatEther } from 'viem';
import { CONTRACTS } from '../config/contracts';
import { CONFIDENTIAL_IDENTITY_REGISTRY_ABI, INSTITUTIONAL_SENTINEL_HOOK_ABI, SENTINEL_CLEARING_HOUSE_ABI } from '../config/abis';

export default function Compliance() {
  const { isConnected, address, chain } = useAccount();
  const { switchChainAsync } = useSwitchChain();
  const [addressToFreeze, setAddressToFreeze] = useState('');

  // 1. Read USDC Debt from Hook (targeting Base Sepolia 84532)
  const { data: rawUsdcDebt } = useReadContract({
    address: CONTRACTS.HOOK,
    abi: INSTITUTIONAL_SENTINEL_HOOK_ABI,
    functionName: 'retailDebtLedger',
    args: [CONTRACTS.MOCK_USDC],
    chainId: 84532,
    query: {
      refetchInterval: 3000,
    }
  });

  // 2. Read WETH Debt from Hook (targeting Base Sepolia 84532)
  const { data: rawWethDebt } = useReadContract({
    address: CONTRACTS.HOOK,
    abi: INSTITUTIONAL_SENTINEL_HOOK_ABI,
    functionName: 'retailDebtLedger',
    args: [CONTRACTS.MOCK_WETH],
    chainId: 84532,
    query: {
      refetchInterval: 3000,
    }
  });

  // Write contract for compliance controls (Freeze/Unfreeze) on Base Sepolia
  const { 
    writeContract: writeCompliance, 
    data: complianceHash, 
    isPending: isCompliancePending, 
    error: complianceError 
  } = useWriteContract();

  const { isLoading: isComplianceConfirming, isSuccess: isComplianceConfirmed } = useWaitForTransactionReceipt({
    hash: complianceHash,
  });

  // Write contract for manual clearance trigger on Lasna Testnet
  const { 
    writeContract: writeClearance, 
    data: clearanceHash, 
    isPending: isClearancePending, 
    error: clearanceError 
  } = useWriteContract();

  const { isLoading: isClearanceConfirming, isSuccess: isClearanceConfirmed } = useWaitForTransactionReceipt({
    hash: clearanceHash,
  });

  // Format debts
  const usdcDebtVal = rawUsdcDebt ? Number(formatUnits(rawUsdcDebt, 6)) : 0;
  const wethDebtVal = rawWethDebt ? Number(formatEther(rawWethDebt)) : 0;

  const usdcDebtStr = usdcDebtVal.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const wethDebtStr = wethDebtVal.toLocaleString(undefined, { minimumFractionDigits: 4, maximumFractionDigits: 4 });

  const handleFreeze = async (freeze: boolean) => {
    if (!addressToFreeze) return;
    try {
      if (chain?.id !== 84532) {
        await switchChainAsync({ chainId: 84532 });
      }
      writeCompliance({
        address: CONTRACTS.REGISTRY,
        abi: CONFIDENTIAL_IDENTITY_REGISTRY_ABI,
        functionName: 'setFreezeStatus',
        args: [addressToFreeze, freeze],
      });
    } catch (e) {
      console.error('Switch or Freeze transaction failed', e);
    }
  };

  const handleManualTrigger = async (token: 'usdc' | 'weth') => {
    const tokenAddress = token === 'usdc' ? CONTRACTS.MOCK_USDC : CONTRACTS.MOCK_WETH;
    const rawDebt = token === 'usdc' ? (rawUsdcDebt || 0n) : (rawWethDebt || 0n);
    
    try {
      if (chain?.id !== 5318007) {
        await switchChainAsync({ chainId: 5318007 });
      }
      writeClearance({
        address: CONTRACTS.CLEARING_HOUSE,
        abi: SENTINEL_CLEARING_HOUSE_ABI,
        functionName: 'manualTrigger',
        args: [tokenAddress, rawDebt],
      });
    } catch (e) {
      console.error('Switch or Clearance transaction failed', e);
    }
  };

  if (!isConnected) {
    return (
      <div className="flex flex-col items-center justify-center min-h-[60vh]">
        <ShieldAlert className="w-12 h-12 text-textMuted mb-4" />
        <h2 className="text-2xl font-bold mb-2">Connect Wallet</h2>
        <p className="text-textMuted text-center max-w-md">
          Please connect your wallet to access the Compliance & Clearance Panel.
        </p>
      </div>
    );
  }

  const isComplianceBusy = isCompliancePending || isComplianceConfirming;
  const isClearanceBusy = isClearancePending || isClearanceConfirming;

  return (
    <div className="max-w-5xl mx-auto space-y-8">
      <div className="flex justify-between items-end">
        <div>
          <h1 className="text-3xl font-bold mb-2">Compliance & Clearance Panel</h1>
          <p className="text-textMuted">Officer tools for manual intervention and Market Maker automated clearance views.</p>
        </div>
        <div className="text-right">
          <div className="text-xs text-textMuted mb-1">Wallet Network</div>
          <span className={`text-xs px-3 py-1.5 rounded-full border font-mono font-semibold ${
            chain?.id === 5318007 
              ? "bg-blue-500/10 text-blue-400 border-blue-500/20" 
              : chain?.id === 84532
              ? "bg-emerald-500/10 text-emerald-400 border-emerald-500/20"
              : "bg-yellow-500/10 text-yellow-400 border-yellow-500/20"
          }`}>
            {chain?.name || `Chain ID ${chain?.id || 'Unknown'}`}
          </span>
        </div>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-2 gap-8">
        {/* Compliance Officer View */}
        <div className="glass-panel p-8 rounded-2xl space-y-6">
          <div className="flex items-center space-x-3 mb-4">
            <ShieldAlert className="w-6 h-6 text-danger" />
            <h2 className="text-xl font-bold">Officer Controls</h2>
          </div>
          
          <div className="space-y-4">
            <div className="bg-danger/10 border border-danger/20 rounded-xl p-4 flex items-start space-x-3">
              <AlertTriangle className="w-5 h-5 text-danger shrink-0 mt-0.5" />
              <p className="text-sm text-danger/90 leading-relaxed">
                Emergency freeze operations immediately halt an institution's ability to add or remove liquidity. 
                Swaps may still execute depending on pool configuration.
              </p>
            </div>

            <div>
              <label className="block text-sm font-medium text-textMuted mb-2">Target Institution Address</label>
              <input 
                type="text"
                placeholder="0x..."
                value={addressToFreeze}
                onChange={(e) => setAddressToFreeze(e.target.value)}
                className="w-full bg-surface border border-borderSubtle rounded-xl px-4 py-3 outline-none focus:border-danger/50 transition-colors font-mono text-sm"
              />
            </div>

            {isComplianceConfirmed && (
              <div className="bg-primary/10 border border-primary/20 text-primary p-3 rounded-xl text-center text-sm font-medium">
                Compliance status updated successfully!
              </div>
            )}

            {complianceError && (
              <div className="bg-red-500/10 border border-red-500/20 text-red-500 p-3 rounded-xl text-center text-sm font-medium break-words">
                Error: {complianceError.message || 'Action failed'}
              </div>
            )}

            <div className="grid grid-cols-2 gap-4 pt-2">
              <button 
                onClick={() => handleFreeze(true)}
                disabled={isComplianceBusy || !addressToFreeze}
                className="bg-danger/10 hover:bg-danger/20 text-danger border border-danger/20 px-4 py-3 rounded-xl font-semibold transition-colors flex justify-center items-center disabled:opacity-50 disabled:cursor-not-allowed"
              >
                {isComplianceBusy ? <Loader2 className="w-4 h-4 mr-2 animate-spin" /> : <ShieldAlert className="w-4 h-4 mr-2" />}
                Freeze
              </button>
              <button 
                onClick={() => handleFreeze(false)}
                disabled={isComplianceBusy || !addressToFreeze}
                className="bg-primary/10 hover:bg-primary/20 text-primary border border-primary/20 px-4 py-3 rounded-xl font-semibold transition-colors flex justify-center items-center disabled:opacity-50 disabled:cursor-not-allowed"
              >
                {isComplianceBusy ? <Loader2 className="w-4 h-4 mr-2 animate-spin" /> : <ShieldCheck className="w-4 h-4 mr-2" />}
                Unfreeze
              </button>
            </div>
          </div>
        </div>

        {/* Market Maker Clearance View */}
        <div className="glass-panel p-8 rounded-2xl space-y-6">
          <div className="flex items-center justify-between mb-4">
            <div className="flex items-center space-x-3">
              <Zap className="w-6 h-6 text-blue-400" />
              <h2 className="text-xl font-bold">Reactive Clearance</h2>
            </div>
            <span className="bg-blue-500/10 text-blue-400 text-xs px-2 py-1 rounded border border-blue-500/20 font-mono">
              Lasna Testnet
            </span>
          </div>

          <p className="text-sm text-textMuted leading-relaxed">
            Retail imbalances are tracked in the Hook's <code className="text-primary">retailDebtLedger</code> on Base Sepolia. 
            The Reactive Network RSC triggers clearance swaps <strong className="text-white">automatically</strong> when thresholds are met. 
            The buttons below invoke the sandbox <code className="text-primary">manualTrigger()</code> on Lasna for demonstration purposes, bypassing the 10-swap limit.
          </p>

          {isClearanceConfirmed && (
            <div className="bg-primary/10 border border-primary/20 text-primary p-3 rounded-xl text-center text-sm font-medium">
              Clearance callback triggered successfully on Lasna!
            </div>
          )}

          {clearanceError && (
            <div className="bg-red-500/10 border border-red-500/20 text-red-500 p-3 rounded-xl text-center text-sm font-medium break-words">
              Error: {clearanceError.message || 'Trigger failed'}
            </div>
          )}

          <div className="space-y-3">
            <div className="bg-surfaceHighlight border border-borderSubtle rounded-xl p-4 flex justify-between items-center">
              <div>
                <div className="text-xs text-textMuted mb-1">Accumulated Retail Imbalance (USDC)</div>
                <div className="font-mono font-bold text-lg text-danger">{usdcDebtVal < 0 ? '' : '+'}{usdcDebtStr}</div>
              </div>
              <button 
                onClick={() => handleManualTrigger('usdc')}
                disabled={isClearanceBusy}
                className="text-xs bg-surface border border-borderSubtle hover:border-blue-400/50 px-3 py-1.5 rounded-lg transition-colors flex items-center disabled:opacity-50"
              >
                {isClearanceBusy ? <Loader2 className="w-3 h-3 mr-1 animate-spin" /> : <Zap className="w-3 h-3 mr-1" />}
                Force Sandbox Trigger
              </button>
            </div>

            <div className="bg-surfaceHighlight border border-borderSubtle rounded-xl p-4 flex justify-between items-center">
              <div>
                <div className="text-xs text-textMuted mb-1">Accumulated Retail Imbalance (WETH)</div>
                <div className="font-mono font-bold text-lg text-primary">{wethDebtVal < 0 ? '' : '+'}{wethDebtStr}</div>
              </div>
              <button 
                onClick={() => handleManualTrigger('weth')}
                disabled={isClearanceBusy}
                className="text-xs bg-surface border border-borderSubtle hover:border-blue-400/50 px-3 py-1.5 rounded-lg transition-colors flex items-center disabled:opacity-50"
              >
                {isClearanceBusy ? <Loader2 className="w-3 h-3 mr-1 animate-spin" /> : <Zap className="w-3 h-3 mr-1" />}
                Force Sandbox Trigger
              </button>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
