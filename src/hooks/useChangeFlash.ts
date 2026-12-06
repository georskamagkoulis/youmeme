import { useEffect, useState } from 'react'

/**
 * true for `ms` milliseconds every time `value` changes (never on the first
 * render, and never when the old value was '' = "not known yet", e.g. loading).
 * Used to play a short animation when something in the lobby changes: the
 * settings, the host, "we are enough now".
 *
 * Like a Java field that remembers the last value: we compare during render
 * (React's "adjust state when a value changes" pattern) and a timer turns the
 * flash off again.
 */
export function useChangeFlash(value: string, ms: number): boolean {
  const [last, setLast] = useState(value)
  const [on, setOn] = useState(false)

  if (value !== last) {
    setLast(value)
    if (last !== '') setOn(true)
  }

  useEffect(() => {
    if (!on) return
    const id = setTimeout(() => setOn(false), ms)
    return () => clearTimeout(id) // a new change restarts the timer
  }, [on, value, ms])

  return on
}
