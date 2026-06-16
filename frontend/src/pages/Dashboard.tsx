import { useAccount, useReadContract, useWriteContract } from 'wagmi';
import { CheckCircle2, AlertCircle, Loader2 } from 'lucide-react';
import { cn } from '../utils/cn';
import { CONTRACTS } from '../config/contracts';
import { CONFIDENTIAL_IDENTITY_REGISTRY_ABI } from '../config/abis';

export default function Dashboard() {
  const { isConnected, address } = useAccount();

  // 1. Read attestationCache (verified status)
  const { data: isVerified } = useReadContract({
    address: CONTRACTS.REGISTRY,
    abi: CONFIDENTIAL_IDENTITY_REGISTRY_ABI,
    functionName: 'attestationCache',
    args: address ? [address] : undefined,
    query: {
      enabled: !!address,
      refetchInterval: 3000, // Poll every 3 seconds for dynamic UI updates
    }
  });

  // 2. Read pendingAttestation (pending status block)
  const { data: pendingBlock } = useReadContract({
    address: CONTRACTS.REGISTRY,
    abi: CONFIDENTIAL_IDENTITY_REGISTRY_ABI,
    functionName: 'pendingAttestation',
    args: address ? [address] : undefined,
    query: {
      enabled: !!address,
      refetchInterval: 3000,
    }
  });

  const { writeContract, isPending: isTxPending } = useWriteContract();

  // Compute status based on chain state
  const status: 'unverified' | 'pending' | 'verified' = 
    isVerified ? 'verified' : 
    (pendingBlock && pendingBlock > 0n) ? 'pending' : 
    'unverified';

  const handleRequestAttestation = () => {
    if (!address) return;
    writeContract({
      address: CONTRACTS.REGISTRY,
      abi: CONFIDENTIAL_IDENTITY_REGISTRY_ABI,
      functionName: 'requestAttestation',
      args: [address],
    });
  };

  if (!isConnected) {
    return (
      <div className="flex flex-col items-center justify-center min-h-[60vh]">
        <AlertCircle className="w-12 h-12 text-textMuted mb-4" />
        <h2 className="text-2xl font-bold mb-2">Connect Wallet</h2>
        <p className="text-textMuted text-center max-w-md">
          Please connect your wallet to access the Institutional Dashboard and request compliance attestation.
        </p>
      </div>
    );
  }

  return (
    <div className="max-w-3xl mx-auto space-y-8">
      <div>
        <h1 className="text-3xl font-bold mb-2">Institutional Dashboard</h1>
        <p className="text-textMuted">Manage your organization's compliance standing and FHE identity credentials.</p>
      </div>

      <div className="glass-panel p-8 rounded-2xl space-y-8">
        <div className="flex items-center justify-between border-b border-borderSubtle pb-6">
          <div>
            <h3 className="text-lg font-semibold mb-1">Current Status</h3>
            <p className="text-sm text-textMuted">Base Sepolia Network</p>
          </div>
          
          <div className={cn(
            "px-4 py-2 rounded-full border flex items-center space-x-2 font-medium text-sm",
            status === 'verified' ? "bg-primary/10 border-primary text-primary" :
            status === 'pending' ? "bg-yellow-500/10 border-yellow-500 text-yellow-500" :
            "bg-surfaceHighlight border-borderSubtle text-textMuted"
          )}>
            {status === 'verified' && <CheckCircle2 className="w-4 h-4" />}
            {status === 'pending' && <Loader2 className="w-4 h-4 animate-spin" />}
            {status === 'unverified' && <AlertCircle className="w-4 h-4" />}
            <span className="capitalize">{status}</span>
          </div>
        </div>

        <div className="space-y-6">
          <div>
            <label className="block text-sm font-medium text-textMuted mb-2">Registered Address</label>
            <div className="bg-surfaceHighlight border border-borderSubtle rounded-xl p-4 font-mono text-sm break-all">
              {address}
            </div>
          </div>

          <div>
            <label className="block text-sm font-medium text-textMuted mb-2">Jurisdiction Code (CoFHE Encrypted)</label>
            <div className="bg-surfaceHighlight border border-borderSubtle rounded-xl p-4 font-mono text-sm text-primary/70">
              {status === 'unverified' ? 'Not submitted' : '0x8b4f...e31a (Encrypted)'}
            </div>
          </div>

          <div className="pt-4">
            <button
              onClick={handleRequestAttestation}
              disabled={status !== 'unverified' || isTxPending}
              className="w-full btn-glow bg-primary text-black font-bold py-4 rounded-xl disabled:opacity-50 disabled:cursor-not-allowed transition-all flex items-center justify-center space-x-2"
            >
              {isTxPending && <Loader2 className="w-5 h-5 animate-spin" />}
              <span>
                {isTxPending ? 'Confirming in Wallet...' :
                 status === 'unverified' ? 'Request CoFHE Attestation' : 
                 status === 'pending' ? 'Evaluation in Progress...' : 
                 'Attestation Active'}
              </span>
            </button>
            <p className="text-xs text-center text-textMuted mt-4">
              Identity data is processed securely off-chain via the Fhenix Coprocessor. 
              The on-chain registry only stores O(1) boolean proofs.
            </p>
          </div>
        </div>
      </div>
    </div>
  );
}
