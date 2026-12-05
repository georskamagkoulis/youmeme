import { useEffect } from 'react'
import { sendHeartbeat } from '../lib/game'

const HEARTBEAT_MS = 10_000

/**
 * Tells the server "I am still here" every 10 seconds, and right away when
 * the phone is unlocked or the tab comes back. The server marks players
 * without a heartbeat for 30 seconds as inactive.
 */
export function useHeartbeat(roomId: string) {
  useEffect(() => {
    const beat = () => void sendHeartbeat().catch(() => {}) // offline: the next beat retries
    beat()
    const id = setInterval(beat, HEARTBEAT_MS)

    const onVisible = () => {
      if (document.visibilityState === 'visible') beat()
    }
    document.addEventListener('visibilitychange', onVisible)

    return () => {
      clearInterval(id)
      document.removeEventListener('visibilitychange', onVisible)
    }
  }, [roomId])
}
