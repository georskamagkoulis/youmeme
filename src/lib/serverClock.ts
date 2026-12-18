/**
 * A phone's clock can be wrong by many seconds, but phase_ends_at is in server
 * time. So we measure the difference once and correct our own clock with it.
 * All times here are milliseconds, like Date.now().
 */

const SAMPLES = 3

/** One question to the server: when we asked, what it said, when the answer came. */
export interface ClockSample {
  sentAt: number // phone time
  serverTime: number // server time
  receivedAt: number // phone time
}

let offsetMs = 0 // server clock minus phone clock; 0 until the first sync

/**
 * Server clock minus phone clock. We assume the server answered halfway
 * through the trip, so the error is at most half of the trip time. That is
 * why we trust the fastest sample. Returns null if there are no samples.
 */
export function estimateOffset(samples: ClockSample[]): number | null {
  let best: ClockSample | null = null
  for (const s of samples) {
    if (s.receivedAt < s.sentAt) continue // the phone's clock was changed midway
    if (!best || s.receivedAt - s.sentAt < best.receivedAt - best.sentAt) best = s
  }
  if (!best) return null
  return best.serverTime - (best.sentAt + best.receivedAt) / 2
}

/** The current time on the server's clock. Use it for anything compared with phase_ends_at. */
export function serverNow(): number {
  return Date.now() + offsetMs
}

/**
 * Measures the offset again. Returns false if every request failed; then the
 * previous offset is kept.
 */
export async function syncServerClock(fetchServerTime: () => Promise<number>): Promise<boolean> {
  const samples: ClockSample[] = []
  for (let i = 0; i < SAMPLES; i++) {
    const sentAt = Date.now()
    try {
      const serverTime = await fetchServerTime()
      samples.push({ sentAt, serverTime, receivedAt: Date.now() })
    } catch {
      // network hiccup: the other samples may still work
    }
  }
  const offset = estimateOffset(samples)
  if (offset === null) return false
  offsetMs = offset
  return true
}
