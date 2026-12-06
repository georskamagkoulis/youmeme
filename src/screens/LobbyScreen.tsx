import { useEffect, useRef, useState } from 'react'
import { Button } from '../components/Button'
import { LoadingScreen } from '../components/LoadingScreen'
import { PlayerChip } from '../components/PlayerChip'
import { CategoryPicker } from '../components/CategoryPicker'
import { RoundsPicker } from '../components/RoundsPicker'
import { StatusLine } from '../components/StatusLine'
import { useHeartbeat } from '../hooks/useHeartbeat'
import { useLobby } from '../hooks/useLobby'
import { leaveRoom } from '../lib/rooms'
import { fetchCategories, startGame } from '../lib/game'
import { ChooseScreen } from './ChooseScreen'
import { FinishedScreen } from './FinishedScreen'
import { PausedScreen } from './PausedScreen'
import { ResultsScreen } from './ResultsScreen'
import { VoteScreen } from './VoteScreen'
import { errorMessage } from '../lib/errors'
import { MAX_PLAYERS, MIN_PLAYERS } from '../lib/types'
import type { Category } from '../lib/types'

interface Props {
  roomId: string
  userId: string
  onLeft: () => void
}

function inviteLink(code: string): string {
  return `${window.location.origin}${window.location.pathname}?room=${code}`
}

/** The Clipboard API needs https; on the local dev server (http) fall back to execCommand. */
async function copyText(text: string): Promise<boolean> {
  try {
    await navigator.clipboard.writeText(text)
    return true
  } catch {
    const area = document.createElement('textarea')
    area.value = text
    area.setAttribute('readonly', '')
    area.style.position = 'fixed'
    area.style.opacity = '0'
    document.body.appendChild(area)
    area.select()
    const ok = document.execCommand('copy')
    area.remove()
    return ok
  }
}

export function LobbyScreen({ roomId, userId, onLeft }: Props) {
  const { state, reload } = useLobby(roomId)
  useHeartbeat(roomId) // in every phase, so the server knows who is still here
  const [shareResult, setShareResult] = useState<'copied' | 'failed' | null>(null)
  const [confirmLeave, setConfirmLeave] = useState(false)
  const [leaving, setLeaving] = useState(false)
  const [notice, setNotice] = useState<string | null>(null) // error, e.g. leaving failed
  const [starting, setStarting] = useState(false)
  // null = host has not picked yet: use the room's last value (7 for a new room,
  // the previous game's choice after "play again").
  const [pickedRounds, setPickedRounds] = useState<number | null>(null)
  // Same idea for categories: null = use the room's last choice (Γενικά for a new room).
  const [pickedCategories, setPickedCategories] = useState<string[] | null>(null)
  const [allCategories, setAllCategories] = useState<Category[]>([])
  const timers = useRef<ReturnType<typeof setTimeout>[]>([])

  useEffect(() => {
    const pending = timers.current
    return () => pending.forEach(clearTimeout)
  }, [])

  // The category names for the picker. If this fails the picker is simply not
  // shown and the game starts with the room's current categories.
  useEffect(() => {
    let cancelled = false
    fetchCategories()
      .then((list) => {
        if (!cancelled) setAllCategories(list)
      })
      .catch(() => {})
    return () => {
      cancelled = true
    }
  }, [])

  // Once the game has started, "starting" is done. This screen stays mounted
  // during the whole game, so without this reset the host's buttons would
  // still be locked after "play again" brings everyone back to the lobby.
  // React's "adjust state when a value changes" pattern: remember the last
  // phase we saw, and when it changes, update the state right here.
  const phase = state.status === 'ready' ? state.room.phase : null
  const [lastPhase, setLastPhase] = useState(phase)
  if (phase !== lastPhase) {
    setLastPhase(phase)
    if (phase !== null && phase !== 'lobby') setStarting(false)
  }

  // Room deleted, or we are no longer a member: go back home.
  useEffect(() => {
    if (state.status === 'gone') onLeft()
  }, [state.status, onLeft])

  function later(fn: () => void, ms: number) {
    timers.current.push(setTimeout(fn, ms))
  }

  if (state.status === 'loading' || state.status === 'gone') {
    return <LoadingScreen message="Μπαίνουμε στο δωμάτιο…" />
  }

  if (state.status === 'error') {
    return (
      <div className="screen">
        <StatusLine>Κάτι κόλλησε</StatusLine>
        <div className="screen-body">
          <p className="form-error" role="alert">
            {state.message}
          </p>
        </div>
        <div className="action-bar">
          <Button onClick={() => void reload()}>Δοκίμασε ξανά</Button>
        </div>
      </div>
    )
  }

  const { room, players } = state

  // The game started (for everyone at once, via Realtime): show the choose screen.
  // Fewer than 3 connected during a game: everyone sees the pause screen.
  if (room.paused_seconds !== null) return <PausedScreen room={room} players={players} userId={userId} onLeft={onLeft} />
  if (room.phase === 'choose') return <ChooseScreen room={room} players={players} userId={userId} />
  if (room.phase === 'vote') return <VoteScreen room={room} players={players} userId={userId} />
  if (room.phase === 'results') return <ResultsScreen room={room} players={players} userId={userId} />
  if (room.phase === 'finished') return <FinishedScreen room={room} players={players} userId={userId} onLeft={onLeft} />
  const isHost = room.host_player_id === userId
  const count = players.filter((p) => p.is_active).length // the server only counts connected players
  const enough = count >= MIN_PLAYERS
  const missing = Math.max(0, MIN_PLAYERS - count) // connected players still needed to start
  const rounds = pickedRounds ?? room.total_rounds
  const categories = pickedCategories ?? room.categories

  let status: string
  if (!enough) status = `Περιμένουμε παίκτες (${count}/${MIN_PLAYERS})`
  else if (isHost) status = `Όλοι μέσα; Ξεκίνα! (${count}/${MAX_PLAYERS})`
  else status = `Περιμένουμε τον host να ξεκινήσει (${count}/${MAX_PLAYERS})`

  async function share() {
    const url = inviteLink(room.code)
    if (navigator.share) {
      try {
        await navigator.share({ title: 'YouMeme', text: `Μπες στο δωμάτιο ${room.code}`, url })
        return
      } catch (err) {
        if (err instanceof DOMException && err.name === 'AbortError') return // user closed the share sheet
      }
    }
    setShareResult((await copyText(url)) ? 'copied' : 'failed')
    later(() => setShareResult(null), 2500)
  }

  async function start() {
    setStarting(true)
    setNotice(null)
    try {
      await startGame(rounds, categories) // the server checks both again
      // No navigation here: the room update arrives via Realtime and switches the screen.
    } catch (err) {
      setNotice(errorMessage(err))
      setStarting(false)
    }
  }

  async function leave() {
    // First tap asks, second tap (within 3 seconds) leaves. No popup.
    if (!confirmLeave) {
      setConfirmLeave(true)
      later(() => setConfirmLeave(false), 3000)
      return
    }
    setLeaving(true)
    try {
      await leaveRoom()
      onLeft()
    } catch (err) {
      setNotice(errorMessage(err))
      setLeaving(false)
    }
  }

  return (
    <div className="screen">
      <StatusLine>{status}</StatusLine>

      <div className="screen-body">
        <section className="room-card" aria-label="Κωδικός δωματίου">
          <span className="field-label">Κωδικός δωματίου</span>
          <span className="room-code">{room.code}</span>
          <Button variant="secondary" className="btn-small" onClick={() => void share()}>
            {shareResult === 'copied'
              ? 'Αντιγράφηκε ✓'
              : shareResult === 'failed'
                ? 'Πες τους τον κωδικό'
                : 'Κοινοποίησε link'}
          </Button>
        </section>

        <section className="lobby-section" aria-label="Παίκτες">
          <div className="section-head">
            <span className="field-label">Παίκτες</span>
            <span className="section-count">
              {players.length}/{MAX_PLAYERS}
            </span>
          </div>
          <ul className="player-grid">
            {players.map((p) => (
              <PlayerChip
                key={p.id}
                nickname={p.nickname}
                isHost={p.id === room.host_player_id}
                isMe={p.id === userId}
                inactive={!p.is_active}
              />
            ))}
          </ul>
          {missing > 0 && (
            <p className="action-hint">
              {missing === 1 ? 'Χρειαζόμαστε άλλον 1 για να ξεκινήσουμε' : `Χρειαζόμαστε άλλους ${missing} για να ξεκινήσουμε`}
            </p>
          )}
        </section>

        {isHost && allCategories.length > 1 && (
          <CategoryPicker
            categories={allCategories}
            value={categories}
            disabled={starting}
            onChange={setPickedCategories}
          />
        )}

        {isHost && <RoundsPicker value={rounds} disabled={starting} onChange={setPickedRounds} />}

        {notice && (
          <p className="form-error" role="alert">
            {notice}
          </p>
        )}
      </div>

      <div className="action-bar">
        {isHost && (
          <>
            <Button disabled={!enough} pending={starting} onClick={() => void start()}>
              Ξεκίνα το παιχνίδι
            </Button>
          </>
        )}
        <Button
          variant="ghost"
          className={confirmLeave ? 'btn-danger' : ''}
          pending={leaving}
          onClick={() => void leave()}
        >
          {confirmLeave ? 'Σίγουρα; Πάτα ξανά' : 'Φύγε από το δωμάτιο'}
        </Button>
      </div>
    </div>
  )
}
