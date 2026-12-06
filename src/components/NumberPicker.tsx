interface Props {
  legend: string // e.g. "Γύροι"
  name: string // radio group name, unique per screen (e.g. "rounds")
  min: number
  max: number
  value: number
  disabled?: boolean
  onChange: (value: number) => void
}

/**
 * Pick one number from min to max with one tap (rounds 5-10, players 3-8).
 * Real radio buttons (hidden, styled through their label), so screen readers
 * and keyboards treat it as "pick one of these".
 */
export function NumberPicker({ legend, name, min, max, value, disabled = false, onChange }: Props) {
  // e.g. min 5, max 10 -> [5, 6, 7, 8, 9, 10]
  const options = Array.from({ length: max - min + 1 }, (_, i) => min + i)

  return (
    <fieldset className="rounds-picker" disabled={disabled}>
      <legend className="field-label">{legend}</legend>
      <div className="rounds-options">
        {options.map((n) => (
          <label key={n} className={`rounds-option ${n === value ? 'rounds-option-on' : ''}`}>
            <input
              type="radio"
              name={name}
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
