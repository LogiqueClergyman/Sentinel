import { ReactNode } from 'react';
import { Link, useLocation } from 'react-router-dom';
import { Shield, ArrowRightLeft, Settings, LayoutDashboard, Wallet } from 'lucide-react';
import { useAccount, useConnect, useDisconnect } from 'wagmi';
import { injected } from 'wagmi/connectors';
import { cn } from '../../utils/cn';

export function Layout({ children }: { children: ReactNode }) {
  const { address, isConnected } = useAccount();
  const { connect } = useConnect();
  const { disconnect } = useDisconnect();
  const location = useLocation();

  const navLinks = [
    { name: 'Pitch', path: '/', icon: Shield },
    { name: 'Dashboard', path: '/dashboard', icon: LayoutDashboard },
    { name: 'Swap', path: '/swap', icon: ArrowRightLeft },
    { name: 'Compliance Panel', path: '/compliance', icon: Settings },
  ];

  return (
    <div className="min-h-screen flex flex-col relative overflow-hidden">
      {/* Background glow effects */}
      <div className="absolute top-0 left-1/2 -translate-x-1/2 w-[800px] h-[400px] bg-hero-glow pointer-events-none" />

      {/* Navbar */}
      <header className="border-b border-borderSubtle bg-surfaceHighlight/50 backdrop-blur-md sticky top-0 z-50">
        <div className="max-w-7xl mx-auto px-6 h-16 flex items-center justify-between">
          <Link to="/" className="flex items-center space-x-2 text-primary">
            <Shield className="w-6 h-6" />
            <span className="font-bold text-xl tracking-tight text-white">
              Sentinel<span className="text-primary">.</span>
            </span>
          </Link>
          
          <nav className="hidden md:flex items-center space-x-8">
            {navLinks.map((link) => {
              const Icon = link.icon;
              const isActive = location.pathname === link.path;
              return (
                <Link
                  key={link.path}
                  to={link.path}
                  className={cn(
                    "flex items-center space-x-1.5 text-sm font-medium transition-colors",
                    isActive ? "text-primary" : "text-textMuted hover:text-white"
                  )}
                >
                  <Icon className="w-4 h-4" />
                  <span>{link.name}</span>
                </Link>
              );
            })}
          </nav>

          <div className="flex items-center">
            {isConnected ? (
              <button
                onClick={() => disconnect()}
                className="flex items-center space-x-2 bg-surfaceHighlight border border-borderSubtle px-4 py-2 rounded-full text-sm hover:border-primary/50 transition-colors"
              >
                <Wallet className="w-4 h-4 text-primary" />
                <span className="font-mono text-textMuted">
                  {address?.slice(0, 6)}...{address?.slice(-4)}
                </span>
              </button>
            ) : (
              <button
                onClick={() => connect({ connector: injected() })}
                className="btn-glow bg-primary text-black px-5 py-2 rounded-full text-sm font-semibold flex items-center space-x-2"
              >
                <Wallet className="w-4 h-4" />
                <span>Connect Wallet</span>
              </button>
            )}
          </div>
        </div>
      </header>

      {/* Main Content */}
      <main className="flex-1 max-w-7xl w-full mx-auto px-6 py-8 relative z-10">
        {children}
      </main>
    </div>
  );
}
