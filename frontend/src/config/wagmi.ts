import { http, createConfig } from 'wagmi';
import { baseSepolia } from 'wagmi/chains';
import { defineChain } from 'viem';

export const lasna = defineChain({
  id: 5318007,
  name: 'Reactive Lasna Testnet',
  nativeCurrency: { name: 'REACT', symbol: 'REACT', decimals: 18 },
  rpcUrls: {
    default: { http: ['https://lasna-rpc.rnk.dev/'] },
  },
});

export const config = createConfig({
  chains: [baseSepolia, lasna],
  transports: {
    [baseSepolia.id]: http('https://sepolia.base.org'),
    [lasna.id]: http('https://lasna-rpc.rnk.dev/'),
  },
});
