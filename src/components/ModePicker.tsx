import type { GameMode } from '../lib/types'
import { MODE_NAMES } from '../lib/types'

const MODES: { id: GameMode; hint: string }[] = [
  { id: 'classic', hint: 'Βγαίνει μια κατάσταση και παίζεις το meme που της ταιριάζει.' },
  { id: 'caption', hint: 'Βγαίνει ένα meme για όλους και γράφεις τη λεζάντα του.' },
]

interface Props {
  value: GameMode
  disabled?: boolean
  onChange: (mode: GameMode) => void
}

/** Host only: classic or caption mode. Radios, because exactly one is on. */
export function ModePicker({ value, disabled = false, onChange }: Props) {
  return (
    <fieldset className="category-picker" disabled={disabled}>
      <legend className="field-label">Παιχνίδι</legend>
      <div className="category-options">
        {MODES.map((m) => (
          <label key={m.id} className={`rounds-option ${m.id === value ? 'rounds-option-on' : ''}`}>
            <input
              type="radio"
              name="game-mode"
              checked={m.id === value}
              onChange={() => {
                navigator.vibrate?.(10)
                onChange(m.id)
              }}
            />
            {MODE_NAMES[m.id]}
          </label>
        ))}
      </div>
      <p className="field-hint mode-hint">{MODES.find((m) => m.id === value)?.hint}</p>
    </fieldset>
  )
}
