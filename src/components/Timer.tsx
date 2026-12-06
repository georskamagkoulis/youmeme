const URGENT_SECONDS = 5

interface Props {
  secondsLeft: number
  totalSeconds: number
}

/**
 * Shrinking bar + a small box with the seconds ("18 δ"), side by side.
 * Both read the same secondsLeft: there is only one timer. Red in the last 5 seconds.
 */
export function Timer({ secondsLeft, totalSeconds }: Props) {
  const urgent = secondsLeft <= URGENT_SECONDS
  const progress = Math.min(1, secondsLeft / totalSeconds)

  return (
    <div
      className={`timer-row ${urgent ? 'timer-urgent' : ''}`}
      role="timer"
      aria-label={`Απομένουν ${secondsLeft} δευτερόλεπτα`}
    >
      <div className="timer">
        <div className="timer-bar" style={{ transform: `scaleX(${progress})` }} />
      </div>
      <span className="timer-seconds" aria-hidden="true">
        {secondsLeft} δ
      </span>
    </div>
  )
}
