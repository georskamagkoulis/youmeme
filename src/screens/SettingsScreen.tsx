import { useState } from 'react'
import { Button } from '../components/Button'
import { CategoryPicker } from '../components/CategoryPicker'
import { ModePicker } from '../components/ModePicker'
import { NumberPicker } from '../components/NumberPicker'
import { StatusLine } from '../components/StatusLine'
import { updateSettings } from '../lib/game'
import { errorMessage } from '../lib/errors'
import type { Category, Room } from '../lib/types'
import { MAX_PLAYERS, MAX_ROUNDS, MIN_PLAYERS, MIN_ROUNDS } from '../lib/types'

interface Props {
  room: Room
  playerCount: number // players in the room now: the limit cannot go below it
  categories: Category[] // all categories (empty if they failed to load)
  onClose: () => void
}

/**
 * Host only: "Ρυθμίσεις παιχνιδιού". The choices are a local draft until
 * "Έτοιμο" saves them on the server; then Realtime updates every lobby.
 * The ✕ at the top right closes without saving.
 */
export function SettingsScreen({ room, playerCount, categories, onClose }: Props) {
  const [rounds, setRounds] = useState(room.total_rounds)
  const [mode, setMode] = useState(room.game_mode)
  const [picked, setPicked] = useState(room.categories)
  const [maxPlayers, setMaxPlayers] = useState(room.max_players)
  const [saving, setSaving] = useState(false)
  const [notice, setNotice] = useState<string | null>(null)
  // Never below the players already inside (the server checks it too).
  const limit = Math.max(maxPlayers, playerCount)

  async function save() {
    setSaving(true)
    setNotice(null)
    try {
      await updateSettings(rounds, picked, limit, mode)
      onClose()
    } catch (err) {
      setNotice(errorMessage(err))
      setSaving(false)
    }
  }

  return (
    <div className="screen">
      <div className="settings-header">
        <StatusLine>Ρυθμίσεις παιχνιδιού</StatusLine>
        <button type="button" className="icon-btn" aria-label="Κλείσιμο χωρίς αλλαγές" disabled={saving} onClick={onClose}>
          ✕
        </button>
      </div>

      <div className="screen-body screen-body-top">
        <ModePicker value={mode} disabled={saving} onChange={setMode} />

        <NumberPicker
          legend="Γύροι"
          name="rounds"
          min={MIN_ROUNDS}
          max={MAX_ROUNDS}
          value={rounds}
          disabled={saving}
          onChange={setRounds}
        />

        {/* Caption mode has no situations, so no categories to pick. */}
        {mode === 'classic' && categories.length > 1 && (
          <CategoryPicker categories={categories} value={picked} disabled={saving} onChange={setPicked} />
        )}

        <NumberPicker
          legend="Μέγιστοι παίκτες"
          name="max-players"
          min={Math.max(MIN_PLAYERS, playerCount)}
          max={MAX_PLAYERS}
          value={limit}
          disabled={saving}
          onChange={setMaxPlayers}
        />

        {notice && (
          <p className="form-error" role="alert">
            {notice}
          </p>
        )}
      </div>

      <div className="action-bar">
        <Button pending={saving} onClick={() => void save()}>
          Έτοιμο
        </Button>
      </div>
    </div>
  )
}
