import { MAX_ROUNDS, MIN_ROUNDS } from '../lib/types'

interface Props {
  value: number
  disabled?: boolean
  onChange: (rounds: number) => void
}

// [5, 6, 7, 8, 9, 10]
const OPTIONS = Array.from({ length: MAX_ROUNDS - MIN_ROUNDS + 1 }, (_, i) => MIN_ROUNDS + i)

/**
 * Host only: how many rounds the next game has. One tap per choice.
 * Real radio buttons (hidden, styled through their label), so screen readers
 * and keyboards treat it as "pick one of six".
 */
export function RoundsPicker({ value, disabled = false, onChange }: Props) {
  return (
    <fieldset className="rounds-picker" disabled={disabled}>
      <legend className="field-label">Γύροι</legend>
      <div className="rounds-options">
        {OPTIONS.map((n) => (
          <label key={n} className={`rounds-option ${n === value ? 'rounds-option-on' : ''}`}>
            <input
              type="radio"
              name="rounds"
              value={n}
              checked={n === value}
              onChange={() => {
                navigator.vibrate?.(10)
                onChange(n)
              }}
            />
            {n}
          </label>
        ))}
      </div>
    </fieldset>
  )
}
