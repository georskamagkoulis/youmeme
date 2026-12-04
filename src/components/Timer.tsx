const URGENT_SECONDS = 5

interface Props {
  secondsLeft: number
  totalSeconds: number
}

/** Shrinking bar + number. Turns red in the last 5 seconds. */
export function Timer({ secondsLeft, totalSeconds }: Props) {
  const urgent = secondsLeft <= URGENT_SECONDS
  const progress = Math.min(1, secondsLeft / totalSeconds)

  return (
    <div
      className={`timer ${urgent ? 'timer-urgent' : ''}`}
      role="timer"
      aria-label={`Απομένουν ${secondsLeft} δευτερόλεπτα`}
    >
      <div className="timer-bar" style={{ transform: `scaleX(${progress})` }} />
      <span className="timer-text">{secondsLeft}″</span>
    </div>
  )
}
