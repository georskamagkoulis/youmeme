import { useEffect, useState } from 'react'
import { fetchRoundProgress, type RoundProgress } from '../lib/game'

const POLL_MS = 2500

/**
 * "3/5 played": asks the server every 2.5 seconds while this phase of this
 * round is on screen. Realtime cannot tell us, because RLS hides the other
 * players' submissions and votes, so we poll a function that returns only
 * the two numbers. A hidden tab (locked phone) does not poll.
 */
export function useRoundProgress(phase: string, round: number): RoundProgress | null {
  const key = `${phase}:${round}`
  // Remember which phase/round the numbers belong to, so a new round never
  // shows the previous round's numbers for a moment.
  const [state, setState] = useState<{ key: string; value: RoundProgress | null } | null>(null)

  useEffect(() => {
    let cancelled = false
    const poll = () => {
      if (document.visibilityState !== 'visible') return
      fetchRoundProgress()
        .then((value) => {
          // null too (e.g. paused): never keep showing old numbers.
          if (!cancelled) setState({ key, value })
        })
        .catch(() => {}) // offline: the next poll retries
    }
    poll()
    const id = setInterval(poll, POLL_MS)
    return () => {
      cancelled = true
      clearInterval(id)
    }
  }, [key])

  return state?.key === key ? state.value : null
}
