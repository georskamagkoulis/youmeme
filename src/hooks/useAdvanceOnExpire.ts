import { useEffect } from 'react'
import { advanceIfExpired } from '../lib/game'

const RETRY_MS = 2000

/**
 * When the timer hits 0, ask the server to move to the next phase.
 * If our clock runs a bit ahead of the server's, it answers false,
 * so keep asking until the phase changes (the screen then unmounts
 * and the interval is cleared).
 */
export function useAdvanceOnExpire(expired: boolean) {
  useEffect(() => {
    if (!expired) return
    const tryAdvance = () => void advanceIfExpired().catch(() => {}) // network hiccup: just retry
    tryAdvance()
    const id = setInterval(tryAdvance, RETRY_MS)
    return () => clearInterval(id)
  }, [expired])
}
