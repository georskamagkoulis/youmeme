import { useEffect, useState } from 'react'
import { serverNow } from '../lib/serverClock'

/**
 * Whole seconds left until `endsAt` (never below 0). Updates a few times per second.
 * `endsAt` is server time, so we compare it with serverNow(), not the phone's clock.
 */
export function useCountdown(endsAt: string | null): number {
  const [now, setNow] = useState(() => serverNow())

  useEffect(() => {
    if (!endsAt) return
    const id = setInterval(() => setNow(serverNow()), 250)
    return () => clearInterval(id)
  }, [endsAt])

  if (!endsAt) return 0
  return Math.max(0, Math.ceil((new Date(endsAt).getTime() - now) / 1000))
}
