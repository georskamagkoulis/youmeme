import { useEffect } from 'react'
import { fetchServerTime } from '../lib/game'
import { syncServerClock } from '../lib/serverClock'

const RETRY_MS = 10_000

/**
 * Measures the phone's clock error when we enter a room, and again when the
 * phone is unlocked or the tab comes back (its clock may have been corrected
 * meanwhile). If the server cannot be reached, tries again a bit later.
 */
export function useServerClock() {
  useEffect(() => {
    let stopped = false
    let retry: ReturnType<typeof setTimeout> | undefined

    const sync = async () => {
      clearTimeout(retry)
      const ok = await syncServerClock(fetchServerTime)
      if (ok || stopped) return
      clearTimeout(retry) // another sync may have set one while we waited
      retry = setTimeout(() => void sync(), RETRY_MS)
    }
    void sync()

    const onVisible = () => {
      if (document.visibilityState === 'visible') void sync()
    }
    document.addEventListener('visibilitychange', onVisible)

    return () => {
      stopped = true
      clearTimeout(retry)
      document.removeEventListener('visibilitychange', onVisible)
    }
  }, [])
}
