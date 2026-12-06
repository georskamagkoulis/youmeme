import type { Category } from '../lib/types'

interface Props {
  categories: Category[] // all categories, from the database
  value: string[] // ids currently picked
  disabled?: boolean
  onChange: (ids: string[]) => void
}

/**
 * Host only: which situation categories the next game uses. One or more;
 * picking several mixes them. Checkboxes (not radios) because more than one
 * can be on. The last one cannot be turned off: a game needs at least one.
 */
export function CategoryPicker({ categories, value, disabled = false, onChange }: Props) {
  function toggle(id: string) {
    const on = value.includes(id)
    if (on && value.length === 1) return // keep at least one
    navigator.vibrate?.(10)
    // Keep the database order, whatever order they were tapped in.
    onChange(categories.map((c) => c.id).filter((c) => (c === id ? !on : value.includes(c))))
  }

  return (
    <fieldset className="category-picker" disabled={disabled}>
      <legend className="field-label">Κατηγορίες</legend>
      <div className="category-options">
        {categories.map((c) => {
          const on = value.includes(c.id)
          return (
            <label key={c.id} className={`rounds-option ${on ? 'rounds-option-on' : ''}`}>
              <input type="checkbox" checked={on} onChange={() => toggle(c.id)} />
              {c.name}
            </label>
          )
        })}
      </div>
    </fieldset>
  )
}
