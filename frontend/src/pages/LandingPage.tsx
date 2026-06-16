import { Link } from 'react-router-dom';
import { Shield, Lock, Activity, ArrowRight, Zap } from 'lucide-react';

export default function LandingPage() {
  const features = [
    {
      icon: Lock,
      title: 'CoFHE Identity',
      description: 'Zero-knowledge compliance via Fhenix encrypted jurisdictions. No plaintext PII on-chain.',
    },
    {
      icon: Zap,
      title: 'O(1) Hot-Path Reads',
      description: 'Synchronous boolean caches keep swap gas costs low while enforcing compliance rules.',
    },
    {
      icon: Activity,
      title: 'Dual-Accounting Engine',
      description: 'Tier 1 institutions trade baseline; retail flow is logged and monetized dynamically.',
    },
    {
      icon: Shield,
      title: 'Reactive Clearance',
      description: 'Market makers clear retail debt cross-chain automatically via the Reactive Network.',
    },
  ];

  return (
    <div className="flex flex-col items-center justify-center min-h-[80vh] text-center max-w-4xl mx-auto space-y-16">
      <div className="space-y-6">
        <div className="inline-flex items-center space-x-2 bg-surfaceHighlight border border-borderSubtle px-4 py-2 rounded-full text-sm font-medium text-primary mb-4">
          <span className="relative flex h-2 w-2">
            <span className="animate-ping absolute inline-flex h-full w-full rounded-full bg-primary opacity-75"></span>
            <span className="relative inline-flex rounded-full h-2 w-2 bg-primary"></span>
          </span>
          <span>Uniswap v4 Hookathon Prototype</span>
        </div>
        
        <h1 className="text-6xl font-bold tracking-tight leading-tight">
          Institutional Liquidity, <br />
          <span className="text-transparent bg-clip-text bg-gradient-to-r from-primary to-emerald-400">
            Without Compromise.
          </span>
        </h1>
        
        <p className="text-xl text-textMuted max-w-2xl mx-auto leading-relaxed">
          Sentinel is an asymmetric dual-accounting pool engine that gates institutional liquidity 
          using FHE, whilst dynamically clearing retail imbalances via the Reactive Network.
        </p>

        <div className="flex items-center justify-center space-x-4 pt-8">
          <Link 
            to="/dashboard" 
            className="btn-glow bg-primary text-black px-8 py-4 rounded-xl font-bold text-lg flex items-center space-x-2"
          >
            <span>Launch dApp</span>
            <ArrowRight className="w-5 h-5" />
          </Link>
          <a 
            href="https://github.com/uniswapfoundation/v4-template" 
            target="_blank" 
            rel="noreferrer"
            className="bg-surfaceHighlight border border-borderSubtle hover:border-textMuted text-white px-8 py-4 rounded-xl font-bold text-lg transition-colors"
          >
            Read the Docs
          </a>
        </div>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-2 gap-6 w-full pt-16 border-t border-borderSubtle/50">
        {features.map((feature, i) => {
          const Icon = feature.icon;
          return (
            <div key={i} className="glass-panel p-8 rounded-2xl text-left space-y-4 hover:border-primary/30 transition-colors">
              <div className="bg-primary/10 w-12 h-12 rounded-lg flex items-center justify-center">
                <Icon className="w-6 h-6 text-primary" />
              </div>
              <h3 className="text-xl font-bold">{feature.title}</h3>
              <p className="text-textMuted leading-relaxed">{feature.description}</p>
            </div>
          );
        })}
      </div>
    </div>
  );
}
