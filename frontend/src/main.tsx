import React from 'react';
import ReactDOM from 'react-dom/client';
import { WagmiProvider } from 'wagmi';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { RainbowKitProvider } from '@rainbow-me/rainbowkit';
import '@rainbow-me/rainbowkit/styles.css';
import './styles.css';

const queryClient = new QueryClient();

type BoundaryState = { error?: Error };

class AppErrorBoundary extends React.Component<{ children: React.ReactNode }, BoundaryState> {
  state: BoundaryState = {};

  static getDerivedStateFromError(error: Error): BoundaryState {
    return { error };
  }

  componentDidCatch(error: Error) {
    console.error('[beryl-bits] app crashed:', error);
  }

  render() {
    if (this.state.error) {
      return (
        <div className="crash-screen" role="alert">
          <div className="crash-card">
            <h1>Beryl Bits hit an unexpected error</h1>
            <p>{this.state.error.message}</p>
            <button className="button primary" onClick={() => window.location.reload()}>
              reload
            </button>
          </div>
        </div>
      );
    }
    return this.props.children;
  }
}

function BootError({ error }: { error: Error }) {
  return (
    <div className="crash-screen" role="alert">
      <div className="crash-card">
        <h1>Setup required</h1>
        <p>{error.message}</p>
        <p className="crash-hint">
          Set the missing <code>VITE_*_ADDRESS</code> variables in <code>frontend/.env.local</code> and reload.
        </p>
      </div>
    </div>
  );
}

async function boot() {
  const root = ReactDOM.createRoot(document.getElementById('root')!);
  try {
    const [{ App }, { wagmiConfig }] = await Promise.all([import('./App'), import('./wagmi')]);
    root.render(
      <React.StrictMode>
        <AppErrorBoundary>
          <WagmiProvider config={wagmiConfig}>
            <QueryClientProvider client={queryClient}>
              <RainbowKitProvider locale="en-US">
                <App />
              </RainbowKitProvider>
            </QueryClientProvider>
          </WagmiProvider>
        </AppErrorBoundary>
      </React.StrictMode>,
    );
  } catch (err) {
    root.render(<BootError error={err instanceof Error ? err : new Error(String(err))} />);
  }
}

boot();
