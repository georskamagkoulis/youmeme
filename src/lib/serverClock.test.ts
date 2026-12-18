import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { estimateOffset, serverNow, syncServerClock } from './serverClock'

describe('estimateOffset', () => {
  it('is positive when the phone is behind the server', () => {
    // Trip of 200 ms: the server answered at phone time 1100.
    expect(estimateOffset([{ sentAt: 1000, serverTime: 21_100, receivedAt: 1200 }])).toBe(20_000)
  })

  it('is negative when the phone is ahead', () => {
    expect(estimateOffset([{ sentAt: 30_000, serverTime: 10_050, receivedAt: 30_100 }])).toBe(-20_000)
  })

  it('trusts the fastest sample', () => {
    const slow = { sentAt: 0, serverTime: 9000, receivedAt: 4000 }
    const fast = { sentAt: 5000, serverTime: 10_050, receivedAt: 5100 }
    expect(estimateOffset([slow, fast])).toBe(5000)
  })

  it('ignores a sample where the phone clock jumped back', () => {
    expect(estimateOffset([{ sentAt: 5000, serverTime: 9000, receivedAt: 1000 }])).toBeNull()
  })

  it('is null without samples', () => {
    expect(estimateOffset([])).toBeNull()
  })
})

describe('syncServerClock', () => {
  beforeEach(() => {
    vi.useFakeTimers()
    vi.setSystemTime(100_000)
  })
  afterEach(() => {
    vi.useRealTimers()
  })

  it('corrects serverNow, and keeps the correction when a later sync fails', async () => {
    expect(await syncServerClock(async () => Date.now() + 20_000)).toBe(true)
    expect(serverNow()).toBe(120_000)

    expect(await syncServerClock(async () => Promise.reject(new Error('offline')))).toBe(false)
    expect(serverNow()).toBe(120_000)
  })
})
