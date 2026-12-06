interface Props {
  value: number // 3, 2 or 1
}

/**
 * Full-screen "3, 2, 1" when a game starts. It covers the choose screen, so
 * nobody can pick a card early. The number comes from the server timer
 * (round 1 has 3 extra seconds), so every phone shows the same number.
 */
export function StartCountdown({ value }: Props) {
  return (
    <div className="start-countdown" role="status" aria-live="assertive">
      <p className="field-label">Ετοιμαστείτε!</p>
      {/* key = value: a new element for each number, so its animation plays again. */}
      <span key={value} className="countdown-number">
        {value}
      </span>
    </div>
  )
}
