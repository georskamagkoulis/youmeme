import { useEffect } from 'react'
import { advanceIfExpired } from '../lib/game'

const RETRY_MS = 2000

/**
 * When the timer hits 0, ask the server to move to the next phase.
 * If our clock runs a bit ahead of the server's, it answers false,
 * so keep asking until the phase changes (the screen then unmounts
 * and the interval is cleared).
 *
 * After each answer we also reload the room: if the Realtime message about the
 * new phase got lost, this phone would otherwise stay on the old screen.
 */
export function useAdvanceOnExpire(expired: boolean, reload: () => Promise<void>) {
  useEffect(() => {
    if (!expired) return
    let busy = false // on a slow network, do not start a new try before the last one ends
    const tryAdvance = async () => {
      if (busy) return
      busy = true
      try {
        await advanceIfExpired()
        await reload()
      } catch {
        // network hiccup: just retry
      } finally {
        busy = false
      }
    }
    void tryAdvance()
    const id = setInterval(() => void tryAdvance(), RETRY_MS)
    return () => clearInterval(id)
  }, [expired, reload])
}
