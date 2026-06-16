import { useState, useEffect } from 'react';
import { ArrowDown, Settings2, Activity, Loader2 } from 'lucide-react';
import { useAccount, useReadContract, useWriteContract, useWaitForTransactionReceipt } from 'wagmi';
import { CONTRACTS } from '../config/contracts';
import { CONFIDENTIAL_IDENTITY_REGISTRY_ABI, ERC20_ABI, DEMO_ROUTER_ABI } from '../config/abis';
import { parseUnits, formatUnits } from 'viem';

export default function Swap() {
  const { isConnected, address } = useAccount();
  const [tokenIn, setTokenIn] = useState<'USDC' | 'WETH'>('USDC');
  const [amountIn, setAmountIn] = useState('');
  const [amountOut, setAmountOut] = useState('');
  
  // Read verified status from registry on-chain
  const { data: isVerified } = useReadContract({
    address: CONTRACTS.REGISTRY,
    abi: CONFIDENTIAL_IDENTITY_REGISTRY_ABI,
    functionName: 'attestationCache',
    args: address ? [address] : undefined,
    query: {
      enabled: !!address,
      refetchInterval: 3000,
    }
  }); 

  // Read USDC balance
  const { data: usdcBalanceRaw, refetch: refetchUsdc } = useReadContract({
    address: CONTRACTS.MOCK_USDC,
    abi: ERC20_ABI,
    functionName: 'balanceOf',
    args: address ? [address] : undefined,
    query: { enabled: !!address }
  });

  // Read WETH balance
  const { data: wethBalanceRaw, refetch: refetchWeth } = useReadContract({
    address: CONTRACTS.MOCK_WETH,
    abi: ERC20_ABI,
    functionName: 'balanceOf',
    args: address ? [address] : undefined,
    query: { enabled: !!address }
  });

  // Calculate parsed amount
  const decimals = tokenIn === 'USDC' ? 6 : 18;
  const parsedAmount = amountIn && !isNaN(Number(amountIn)) ? parseUnits(amountIn, decimals) : 0n;
  const tokenAddress = tokenIn === 'USDC' ? CONTRACTS.MOCK_USDC : CONTRACTS.MOCK_WETH;

  // Read token allowance for DemoRouter
  const { data: allowance, refetch: refetchAllowance } = useReadContract({
    address: tokenAddress,
    abi: ERC20_ABI,
    functionName: 'allowance',
    args: address ? [address, CONTRACTS.ROUTER] : undefined,
    query: {
      enabled: !!address,
      refetchInterval: 3000,
    }
  });

  const needsApproval = allowance !== undefined && parsedAmount > 0n && allowance < parsedAmount;

  // Contract write for Swap
  const { writeContract, data: hash, isPending: isTxPending, error } = useWriteContract();
  const { isLoading: isConfirming, isSuccess: isConfirmed } = useWaitForTransactionReceipt({
    hash,
  });

  // Contract write for Approval
  const { writeContract: writeApprove, data: approveHash, isPending: isApprovePending, error: approveError } = useWriteContract();
  const { isLoading: isApproveConfirming, isSuccess: isApproveConfirmed } = useWaitForTransactionReceipt({
    hash: approveHash,
  });

  // Refetch balances and allowance after transaction completes
  useEffect(() => {
    if (isConfirmed || isApproveConfirmed) {
      refetchUsdc();
      refetchWeth();
      refetchAllowance();
      if (isConfirmed) {
        setAmountIn('');
        setAmountOut('');
      }
    }
  }, [isConfirmed, isApproveConfirmed, refetchUsdc, refetchWeth, refetchAllowance]);

  const baseFee = 0.30;
  const premiumFee = 1.00;
  const activeFee = isVerified ? baseFee : (baseFee + premiumFee);

  const ethPrice = 3000;

  // Update amountOut locally whenever amountIn, tokenIn, or activeFee changes
  useEffect(() => {
    if (!amountIn || isNaN(Number(amountIn))) {
      setAmountOut('');
      return;
    }
    const val = Number(amountIn);
    const feeMultiplier = 1 - (activeFee / 100);
    
    if (tokenIn === 'USDC') {
      // USDC to WETH
      setAmountOut(((val / ethPrice) * feeMultiplier).toFixed(6));
    } else {
      // WETH to USDC
      setAmountOut(((val * ethPrice) * feeMultiplier).toFixed(2));
    }
  }, [amountIn, tokenIn, activeFee]);

  const handleReverse = () => {
    setTokenIn(prev => prev === 'USDC' ? 'WETH' : 'USDC');
    setAmountIn('');
    setAmountOut('');
  };

  const handleSwap = () => {
    if (!address || !amountIn || isNaN(Number(amountIn))) return;

    if (needsApproval) {
      // Approve DemoRouter for unlimited spending of this token
      writeApprove({
        address: tokenAddress,
        abi: ERC20_ABI,
        functionName: 'approve',
        args: [CONTRACTS.ROUTER, 115792089237316195423570985008687907853269984665640564039457584007913129639935n], // max uint256
      });
      return;
    }

    const poolKey = {
      currency0: CONTRACTS.MOCK_USDC,
      currency1: CONTRACTS.MOCK_WETH,
      fee: 8388608, // LPFeeLibrary.DYNAMIC_FEE_FLAG
      tickSpacing: 60,
      hooks: CONTRACTS.HOOK
    };

    const zeroForOne = tokenIn === 'USDC';
    const swapParams = {
      zeroForOne,
      amountSpecified: -parsedAmount, // exact-input (negative)
      sqrtPriceLimitX96: zeroForOne
        ? 4295128740n // MIN_SQRT_PRICE + 1
        : 1461446703485210103287273052203988822378723970341n // MAX_SQRT_PRICE - 1
    };

    // Execute swap through DemoRouter
    writeContract({
      address: CONTRACTS.ROUTER,
      abi: DEMO_ROUTER_ABI,
      functionName: 'swap',
      args: [poolKey, swapParams, '0x'],
    });
  };

  const usdcBal = usdcBalanceRaw ? Number(formatUnits(usdcBalanceRaw, 6)).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 }) : '0.00';
  const wethBal = wethBalanceRaw ? Number(formatUnits(wethBalanceRaw, 18)).toLocaleString(undefined, { minimumFractionDigits: 4, maximumFractionDigits: 4 }) : '0.0000';

  const isPending = isTxPending || isConfirming || isApprovePending || isApproveConfirming;
  const buttonText = isApprovePending ? 'Confirming in Wallet...' :
                     isApproveConfirming ? 'Processing Approval...' :
                     isTxPending ? 'Confirming in Wallet...' :
                     isConfirming ? 'Processing Swap...' :
                     needsApproval ? `Approve ${tokenIn}` :
                     'Swap';

  if (!isConnected) {
    return (
      <div className="flex flex-col items-center justify-center min-h-[60vh]">
        <Activity className="w-12 h-12 text-textMuted mb-4" />
        <h2 className="text-2xl font-bold mb-2">Connect Wallet</h2>
        <p className="text-textMuted text-center max-w-md">
          Please connect your wallet to access the Swap Interface and trade mock assets.
        </p>
      </div>
    );
  }

  return (
    <div className="max-w-md mx-auto mt-12 space-y-6">
      <div className="flex items-center justify-between px-2">
        <h1 className="text-2xl font-bold">Swap</h1>
        <button className="p-2 hover:bg-surfaceHighlight rounded-full transition-colors">
          <Settings2 className="w-5 h-5 text-textMuted" />
        </button>
      </div>

      <div className="glass-panel p-2 rounded-3xl relative">
        {/* Token In */}
        <div className="bg-surfaceHighlight hover:bg-surfaceHighlight/80 transition-colors p-4 rounded-2xl mb-1 border border-transparent">
          <div className="flex justify-between items-center mb-2">
            <label className="text-sm text-textMuted font-medium">You pay</label>
            <span className="text-xs text-textMuted">
              Balance: {tokenIn === 'USDC' ? usdcBal : wethBal} {tokenIn}
            </span>
          </div>
          <div className="flex items-center justify-between">
            <input 
              type="number"
              placeholder="0.0"
              value={amountIn}
              onChange={(e) => setAmountIn(e.target.value)}
              className="bg-transparent text-4xl font-semibold outline-none w-full placeholder:text-textMuted/30"
            />
            <div className="bg-surface border border-borderSubtle px-4 py-2 rounded-full font-bold flex items-center space-x-2 shrink-0">
              <div className={`w-5 h-5 rounded-full ${tokenIn === 'USDC' ? 'bg-blue-500' : 'bg-slate-200'}`} />
              <span>{tokenIn}</span>
            </div>
          </div>
          <div className="text-sm text-textMuted mt-2">
            {tokenIn === 'USDC' ? `$${Number(amountIn || 0).toFixed(2)}` : `$${(Number(amountIn || 0) * ethPrice).toFixed(2)}`}
          </div>
        </div>

        {/* Swap Arrow */}
        <div className="absolute left-1/2 -translate-x-1/2 top-1/2 -translate-y-1/2 z-10">
          <button 
            onClick={handleReverse}
            className="bg-surface border-4 border-background p-2 rounded-xl hover:bg-surfaceHighlight transition-colors"
          >
            <ArrowDown className="w-4 h-4" />
          </button>
        </div>

        {/* Token Out */}
        <div className="bg-surfaceHighlight hover:bg-surfaceHighlight/80 transition-colors p-4 rounded-2xl border border-transparent">
          <div className="flex justify-between items-center mb-2">
            <label className="text-sm text-textMuted font-medium">You receive</label>
            <span className="text-xs text-textMuted">
              Balance: {tokenIn === 'USDC' ? wethBal : usdcBal} {tokenIn === 'USDC' ? 'WETH' : 'USDC'}
            </span>
          </div>
          <div className="flex items-center justify-between">
            <input 
              type="number"
              placeholder="0.0"
              value={amountOut}
              readOnly
              className="bg-transparent text-4xl font-semibold outline-none w-full placeholder:text-textMuted/30"
            />
            <div className="bg-surface border border-borderSubtle px-4 py-2 rounded-full font-bold flex items-center space-x-2 shrink-0">
              <div className={`w-5 h-5 rounded-full ${tokenIn === 'USDC' ? 'bg-slate-200' : 'bg-blue-500'}`} />
              <span>{tokenIn === 'USDC' ? 'WETH' : 'USDC'}</span>
            </div>
          </div>
          <div className="text-sm text-textMuted mt-2">
            {tokenIn === 'USDC' ? `$${(Number(amountOut || 0) * ethPrice).toFixed(2)}` : `$${Number(amountOut || 0).toFixed(2)}`}
          </div>
        </div>
      </div>

      <div className="glass-panel rounded-2xl p-4 space-y-3 border border-borderSubtle">
        <div className="flex justify-between text-sm">
          <span className="text-textMuted">Hook Execution Path</span>
          <span className="font-mono text-primary flex items-center">
            <Activity className="w-3 h-3 mr-1" />
            {isVerified ? 'Path A (Tier 1)' : 'Path B (Retail)'}
          </span>
        </div>
        <div className="flex justify-between text-sm">
          <span className="text-textMuted">Dynamic LP Fee</span>
          <span className="font-mono">{activeFee.toFixed(2)}%</span>
        </div>
        {!isVerified && (
          <div className="flex justify-between text-sm">
            <span className="text-textMuted">Compliance Premium</span>
            <span className="font-mono text-danger">+{premiumFee.toFixed(2)}%</span>
          </div>
        )}
      </div>

      {isConfirmed && (
        <div className="bg-primary/10 border border-primary/20 text-primary p-4 rounded-xl text-center text-sm font-medium">
          Swap Successful! Balances updated.
        </div>
      )}

      {isApproveConfirmed && (
        <div className="bg-primary/10 border border-primary/20 text-primary p-4 rounded-xl text-center text-sm font-medium">
          Approval Successful! You can now perform the swap.
        </div>
      )}

      {error && (
        <div className="bg-red-500/10 border border-red-500/20 text-red-500 p-4 rounded-xl text-center text-sm font-medium break-words">
          Error: {error.message || 'Transaction failed'}
        </div>
      )}

      {approveError && (
        <div className="bg-red-500/10 border border-red-500/20 text-red-500 p-4 rounded-xl text-center text-sm font-medium break-words">
          Error: {approveError.message || 'Approval failed'}
        </div>
      )}

      <button 
        onClick={handleSwap}
        disabled={!amountIn || isNaN(Number(amountIn)) || Number(amountIn) <= 0 || isPending}
        className="w-full btn-glow bg-primary text-black font-bold text-lg py-4 rounded-2xl hover:bg-primaryHover transition-all flex items-center justify-center space-x-2 disabled:opacity-50 disabled:cursor-not-allowed"
      >
        {isPending && <Loader2 className="w-5 h-5 animate-spin" />}
        <span>{buttonText}</span>
      </button>
    </div>
  );
}
