import { useEffect, useState } from 'react'

function prefersReducedMotion(): boolean {
  return window.matchMedia('(prefers-reduced-motion: reduce)').matches
}

/**
 * A number that counts from `from` up to `target`, e.g. a score going 3 -> 5.
 * Runs once when the component appears (and again if target changes).
 * With "reduce motion" on, it simply returns the target.
 */
export function useCountUp(target: number, from: number, durationMs = 600, delayMs = 0): number {
  const [value, setValue] = useState(from)
  const skip = from === target || prefersReducedMotion()

  useEffect(() => {
    if (skip) return
    let frame = 0
    const start = performance.now() + delayMs

    // requestAnimationFrame calls tick right before the browser draws the next
    // frame (about 60 times a second). Each call moves the number a bit further.
    function tick(now: number) {
      const t = Math.min(1, Math.max(0, (now - start) / durationMs)) // progress 0..1
      const eased = 1 - (1 - t) ** 3 // fast start, soft landing
      setValue(Math.round(from + (target - from) * eased))
      if (t < 1) frame = requestAnimationFrame(tick)
    }

    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame) // screen closed: stop counting
  }, [target, from, durationMs, delayMs, skip])

  return skip ? target : value
}
