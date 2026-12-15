import { useEffect, useRef } from 'react';

export function useVisibilityPolling(
  load: () => void | Promise<void>,
  intervalMs: number,
  enabled = true,
) {
  const loadRef = useRef(load);
  loadRef.current = load;

  useEffect(() => {
    if (!enabled) return;

    let timer: number | undefined;
    let inFlight = false;

    const run = async () => {
      if (document.visibilityState === 'hidden' || inFlight) return;
      inFlight = true;
      try {
        await loadRef.current();
      } finally {
        inFlight = false;
      }
    };

    const start = () => {
      window.clearInterval(timer);
      timer = window.setInterval(() => void run(), intervalMs);
    };
    const onVisibilityChange = () => {
      if (document.visibilityState === 'visible') {
        void run();
        start();
      } else {
        window.clearInterval(timer);
      }
    };

    if (document.visibilityState === 'visible') {
      void run();
      start();
    }
    document.addEventListener('visibilitychange', onVisibilityChange);
    return () => {
      window.clearInterval(timer);
      document.removeEventListener('visibilitychange', onVisibilityChange);
    };
  }, [enabled, intervalMs]);
}
