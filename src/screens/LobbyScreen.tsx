import { lazy, Suspense, useEffect, useRef, useState, type ReactNode } from 'react'
import { Button } from '../components/Button'
import { LoadingScreen } from '../components/LoadingScreen'
import { InfoButton } from '../components/InfoButton'
import { PlayerList } from '../components/PlayerList'
import { StatusLine } from '../components/StatusLine'
import { useChangeFlash } from '../hooks/useChangeFlash'
import { useHeartbeat } from '../hooks/useHeartbeat'
import { useLobby } from '../hooks/useLobby'
import { useServerClock } from '../hooks/useServerClock'
import { kickPlayer, leaveRoom } from '../lib/rooms'
import { fetchCategories, startGame } from '../lib/game'
import { errorMessage } from '../lib/errors'
import { MIN_PLAYERS, MODE_NAMES } from '../lib/types'
import type { Category } from '../lib/types'

// Lazy loading: these screens (and the QR library) are separate files that the
// phone downloads only when needed, so the first open is faster. The loaders
// are kept here so the lobby can also fetch the game screens early, in the
// background, while everyone waits (see preloadGameScreens).
const loadChoose = () => import('./ChooseScreen')
const loadCaption = () => import('./CaptionScreen')
const loadVote = () => import('./VoteScreen')
const loadResults = () => import('./ResultsScreen')
const loadFinished = () => import('./FinishedScreen')
const loadPaused = () => import('./PausedScreen')
const loadSettings = () => import('./SettingsScreen')

const ChooseScreen = lazy(() => loadChoose().then((m) => ({ default: m.ChooseScreen })))
const CaptionScreen = lazy(() => loadCaption().then((m) => ({ default: m.CaptionScreen })))
const VoteScreen = lazy(() => loadVote().then((m) => ({ default: m.VoteScreen })))
const ResultsScreen = lazy(() => loadResults().then((m) => ({ default: m.ResultsScreen })))
const FinishedScreen = lazy(() => loadFinished().then((m) => ({ default: m.FinishedScreen })))
const PausedScreen = lazy(() => loadPaused().then((m) => ({ default: m.PausedScreen })))
const SettingsScreen = lazy(() => loadSettings().then((m) => ({ default: m.SettingsScreen })))
const JoinQr = lazy(() => import('../components/JoinQr').then((m) => ({ default: m.JoinQr })))

/** Downloads the game screens in the background, so "Ξεκίνα" never waits for them. */
function preloadGameScreens() {
  for (const load of [loadChoose, loadCaption, loadVote, loadResults, loadFinished, loadPaused, loadSettings]) {
    void load().catch(() => {}) // a failed early fetch is retried when the screen is really needed
  }
}

/** While a lazy screen is still downloading (only on a rejoin mid-game), show the loader. */
function withLoading(screen: ReactNode) {
  return <Suspense fallback={<LoadingScreen message="Φορτώνει…" />}>{screen}</Suspense>
}

interface Props {
  roomId: string
  userId: string
  onLeft: (notice?: string) => void // notice: shown on the home screen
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

/** The familiar "copy" icon: two overlapping rounded squares. */
function CopyIcon() {
  return (
    <svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
      <rect x="9" y="9" width="12" height="12" rx="2.5" />
      <path d="M5 15H4.5A1.5 1.5 0 0 1 3 13.5V4.5A1.5 1.5 0 0 1 4.5 3h9A1.5 1.5 0 0 1 15 4.5V5" />
    </svg>
  )
}

/** The usual "settings" gear. */
function GearIcon() {
  return (
    <svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
      <circle cx="12" cy="12" r="3" />
      <path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z" />
    </svg>
  )
}

/** A simple "QR code" icon: three corner squares and a few dots. */
function QrIcon() {
  return (
    <svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinejoin="round">
      <rect x="3" y="3" width="7" height="7" rx="1.5" />
      <rect x="14" y="3" width="7" height="7" rx="1.5" />
      <rect x="3" y="14" width="7" height="7" rx="1.5" />
      <path d="M14 14h3v3h-3zM18 18h3v3h-3zM14 20h1M20 14h1" />
    </svg>
  )
}

function CheckIcon() {
  return (
    <svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round">
      <path d="M5 12.5l4.5 4.5L19 7.5" />
    </svg>
  )
}

export function LobbyScreen({ roomId, userId, onLeft }: Props) {
  const { state, reload } = useLobby(roomId)
  useHeartbeat(roomId) // in every phase, so the server knows who is still here
  useServerClock() // so the timers are right even if this phone's clock is wrong

  // A moment after the lobby opens, fetch the game screens in the background.
  useEffect(() => {
    const id = setTimeout(preloadGameScreens, 1500)
    return () => clearTimeout(id)
  }, [])
  const [copyResult, setCopyResult] = useState<'copied' | 'failed' | null>(null)
  const [showQr, setShowQr] = useState(false) // the join QR code under the room code
  const [confirmLeave, setConfirmLeave] = useState(false)
  const [leaving, setLeaving] = useState(false)
  const [notice, setNotice] = useState<string | null>(null) // error, e.g. leaving failed
  const [starting, setStarting] = useState(false)
  const [showSettings, setShowSettings] = useState(false) // host opened "Ρυθμίσεις παιχνιδιού"
  const [allCategories, setAllCategories] = useState<Category[]>([])
  const timers = useRef<ReturnType<typeof setTimeout>[]>([])
  // Set when WE ask to leave; never reset, so a leave whose answer got lost is not read as a kick.
  const askedToLeave = useRef(false)

  useEffect(() => {
    const pending = timers.current
    return () => pending.forEach(clearTimeout)
  }, [])

  // Category names for the settings card and screen. If this fails we show the
  // ids and the settings screen simply hides the category picker.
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

  // Short "something changed" animations. Hooks must run on every render,
  // so they come before the early returns below ('' = not loaded yet).
  const ready = state.status === 'ready' ? state : null
  const settingsKey = ready
    ? `${ready.room.total_rounds}|${ready.room.categories.join(',')}|${ready.room.max_players}|${ready.room.game_mode}`
    : ''
  const settingsFlash = useChangeFlash(settingsKey, 900)
  const enoughNow = ready ? ready.players.filter((p) => p.is_active).length >= MIN_PLAYERS : null
  const enoughFlash = useChangeFlash(enoughNow === null ? '' : String(enoughNow), 700) && enoughNow === true

  // The last phase we saw while the room was loaded (stays when it turns "gone").
  const [lastReadyPhase, setLastReadyPhase] = useState(phase)
  if (phase !== null && phase !== lastReadyPhase) setLastReadyPhase(phase)

  // Room deleted, or we are no longer a member: go back home. In the lobby,
  // without us pressing "Φύγε", that means the host removed us.
  useEffect(() => {
    if (state.status !== 'gone') return
    const kicked = !askedToLeave.current && lastReadyPhase === 'lobby'
    onLeft(kicked ? 'Σε έβγαλε ο host από το δωμάτιο.' : undefined)
  }, [state.status, onLeft, lastReadyPhase])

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

  // A new key = a brand new screen. Without it, a phone that slept through a
  // whole round would first show the old situation and cards when it wakes up.
  const roundKey = `${room.round_number}-${room.current_situation_id}-${room.current_meme_id}`

  // The game started (for everyone at once, via Realtime): show the choose screen.
  // Fewer than 3 connected during a game: everyone sees the pause screen.
  if (room.paused_seconds !== null)
    return withLoading(<PausedScreen room={room} players={players} userId={userId} onLeft={onLeft} />)
  if (room.phase === 'choose' && room.game_mode === 'caption')
    return withLoading(<CaptionScreen key={roundKey} room={room} players={players} userId={userId} reload={reload} />)
  if (room.phase === 'choose') return withLoading(<ChooseScreen key={roundKey} room={room} players={players} userId={userId} reload={reload} />)
  if (room.phase === 'vote') return withLoading(<VoteScreen key={roundKey} room={room} players={players} userId={userId} reload={reload} />)
  if (room.phase === 'results') return withLoading(<ResultsScreen key={roundKey} room={room} players={players} userId={userId} reload={reload} />)
  if (room.phase === 'finished')
    return withLoading(<FinishedScreen room={room} players={players} userId={userId} onLeft={onLeft} />)
  const isHost = room.host_player_id === userId
  const count = players.filter((p) => p.is_active).length // the server only counts connected players
  const enough = count >= MIN_PLAYERS

  // Settings are saved on the server, so everyone sees the same summary.
  if (showSettings && isHost) {
    return withLoading(
      <SettingsScreen
        room={room}
        playerCount={players.length}
        categories={allCategories}
        onClose={() => setShowSettings(false)}
      />,
    )
  }
  const categoryNames = room.categories
    .map((id) => allCategories.find((c) => c.id === id)?.name ?? id)
    .join(' + ')


  // Copies the invite link (it contains the code): paste it in the group chat.
  async function copyInvite() {
    navigator.vibrate?.(10)
    setCopyResult((await copyText(inviteLink(room.code))) ? 'copied' : 'failed')
    later(() => setCopyResult(null), 2000)
  }

  // "+ Κάλεσε φίλους": open the phone's share menu (Viber, Messenger…) with the link.
  // Without a share menu (most desktop browsers), show the QR and copy the link instead.
  async function shareInvite() {
    const url = inviteLink(room.code)
    if (typeof navigator.share === 'function') {
      try {
        await navigator.share({ title: 'YouMeme', text: `Έλα να παίξουμε YouMeme! Κωδικός: ${room.code}`, url })
        return
      } catch (err) {
        if (err instanceof DOMException && err.name === 'AbortError') return // closed the menu
        // Any other failure: fall through to QR + copy.
      }
    }
    setShowQr(true)
    void copyInvite()
  }

  async function start() {
    setStarting(true)
    setNotice(null)
    try {
      await startGame(room.total_rounds, room.categories) // the saved settings; the server checks them again
      // No navigation here: the room update arrives via Realtime and switches the screen.
    } catch (err) {
      setNotice(errorMessage(err))
      setStarting(false)
    }
  }

  // Host only (the button is only shown to the host; the server checks again).
  async function kick(playerId: string) {
    setNotice(null)
    try {
      await kickPlayer(playerId) // the list updates by itself via Realtime
    } catch (err) {
      setNotice(errorMessage(err))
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
    askedToLeave.current = true
    try {
      await leaveRoom()
      onLeft()
    } catch (err) {
      setNotice(errorMessage(err))
      setLeaving(false)
    }
  }

  return (
    <div className="screen screen-patterned">
      {/* Header: plain page color (no pattern), a thin line under it. Code left, icons right. */}
      <header className="lobby-top room-header">
        <span className="room-code-line">
          <span className="field-label">Κωδικός δωματίου</span>
          <span className="room-code">{room.code}</span>
        </span>
        <span className="copy-feedback" role="status" aria-live="polite">
          {copyResult === 'copied' ? 'Αντιγράφηκε!' : copyResult === 'failed' ? 'Πες τους τον κωδικό' : ''}
        </span>

        <span className="header-icons">
          {/* Only the host has the gear; for the others the icons simply start one place later. */}
          {isHost && (
            <button
              type="button"
              className="icon-btn"
              aria-label="Ρυθμίσεις παιχνιδιού"
              disabled={starting}
              onClick={() => setShowSettings(true)}
            >
              <GearIcon />
            </button>
          )}
          <button
            type="button"
            className="icon-btn"
            aria-label="Αντιγραφή συνδέσμου πρόσκλησης"
            onClick={() => void copyInvite()}
          >
            {copyResult === 'copied' ? <CheckIcon /> : <CopyIcon />}
          </button>
          <button
            type="button"
            className={`icon-btn ${showQr ? 'icon-btn-on' : ''}`}
            aria-label={showQr ? 'Κρύψε το QR code' : 'Δείξε QR code για να μπουν οι άλλοι'}
            aria-expanded={showQr}
            onClick={() => setShowQr((v) => !v)}
          >
            <QrIcon />
          </button>
          <InfoButton />
        </span>
      </header>

      <div className="screen-body screen-body-top">
        {/* The others scan it with their camera: it opens the invite link with the code filled in. */}
        {showQr && (
          <section className="qr-card" aria-label="QR code πρόσκλησης">
            <div className="qr-white">
              {/* Until the QR library arrives: an empty white square of the same size (no jump). */}
              <Suspense fallback={<div className="qr-placeholder" />}>
                <JoinQr link={inviteLink(room.code)} title={`Πρόσκληση στο δωμάτιο ${room.code}`} />
              </Suspense>
            </div>
            <p className="action-hint">Σκάναρε με την κάμερα του κινητού για να μπεις</p>
          </section>
        )}

        <section className="lobby-section" aria-label="Παίκτες">
          {/* The lobby's state lives here: waiting for players, or how many are in. */}
          <div className="section-head">
            <span className="field-label">Παίκτες</span>
            <span
              className={`section-count ${enough ? '' : 'section-waiting'} ${enoughFlash ? 'count-pop' : ''}`}
              role="status"
              aria-live="polite"
            >
              {enough ? (
                `${players.length}/${room.max_players}`
              ) : (
                <>
                  Περιμένουμε
                  <span className="dots" aria-hidden="true">
                    <span>.</span>
                    <span>.</span>
                    <span>.</span>
                  </span>{' '}
                  ({count}/{MIN_PLAYERS})
                </>
              )}
            </span>
          </div>
          <PlayerList
            players={players}
            hostId={room.host_player_id}
            userId={userId}
            canKick={isHost && !starting}
            onKick={kick}
            onInvite={players.length < room.max_players ? () => void shareInvite() : undefined}
          />
        </section>

        {/* Everyone sees the options; the others get a short green flash when the host changes them. */}
        <section
          className={`lobby-section game-options ${settingsFlash && !isHost ? 'settings-flash' : ''}`}
          aria-label="Επιλογές παιχνιδιού"
        >
          <span className="field-label">Επιλογές Παιχνιδιού</span>
          <dl className="options-list">
            <dt>Παιχνίδι</dt>
            <dd>{MODE_NAMES[room.game_mode]}</dd>
            {room.game_mode === 'classic' && (
              <>
                <dt>Κατηγορία</dt>
                <dd>{categoryNames}</dd>
              </>
            )}
            <dt>Γύροι</dt>
            <dd>{room.total_rounds}</dd>
            <dt>Παίκτες</dt>
            <dd>έως {room.max_players}</dd>
          </dl>
        </section>

        {notice && (
          <p className="form-error" role="alert">
            {notice}
          </p>
        )}
      </div>

      <div className="action-bar">
        {isHost && (
          <Button
            className={enoughFlash ? 'btn-wake' : ''}
            disabled={!enough}
            pending={starting}
            onClick={() => void start()}
          >
            Ξεκίνα το παιχνίδι
          </Button>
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
