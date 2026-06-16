/** @type {import('tailwindcss').Config} */
export default {
  content: [
    "./index.html",
    "./src/**/*.{js,ts,jsx,tsx}",
  ],
  theme: {
    extend: {
      colors: {
        background: '#0a0a0a',
        surface: '#111111',
        surfaceHighlight: '#1a1a1a',
        primary: '#c1ff00', // A neon, professional green
        primaryHover: '#d4ff33',
        textMain: '#ffffff',
        textMuted: '#888888',
        borderSubtle: '#222222',
        danger: '#ff4444',
      },
      fontFamily: {
        sans: ['Inter', 'sans-serif'],
        mono: ['JetBrains Mono', 'monospace'],
      },
      backgroundImage: {
        'gradient-radial': 'radial-gradient(var(--tw-gradient-stops))',
        'hero-glow': 'radial-gradient(circle at 50% 0%, rgba(193, 255, 0, 0.15), transparent 60%)',
      }
    },
  },
  plugins: [],
}
