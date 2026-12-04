import { useEffect, useState } from 'react'
import { Button } from '../components/Button'
import { LoadingScreen } from '../components/LoadingScreen'
import { StatusLine } from '../components/StatusLine'
import { useCountdown } from '../hooks/useCountdown'
import { advanceIfExpired, fetchMyHand, fetchMySubmission, fetchSituation, submitCard } from '../lib/game'
import { errorMessage } from '../lib/errors'
import type { MemeCard, Room } from '../lib/types'

const CHOOSE_SECONDS = 45
const URGENT_SECONDS = 5
const EXPIRE_RETRY_MS = 2000

type Load =
  | { status: 'loading' }
  | { status: 'ready'; situation: string; hand: MemeCard[]; submitted: MemeCard | null }
  | { status: 'error'; message: string }

export function ChooseScreen({ room }: { room: Room }) {
  const [load, setLoad] = useState<Load>({ status: 'loading' })
  const [attempt, setAttempt] = useState(0) // bump to retry
  const [selectedId, setSelectedId] = useState<number | null>(null)
  const [sending, setSending] = useState(false)
  const [notice, setNotice] = useState<string | null>(null)
  const secondsLeft = useCountdown(room.phase_ends_at)

  // Load the situation, my hand and (after a refresh) the card I already sent.
  useEffect(() => {
    let cancelled = false // ignore answers that arrive after we moved on
    const situationId = room.current_situation_id
    if (situationId === null) return

    Promise.all([fetchSituation(situationId), fetchMyHand(room.id), fetchMySubmission()])
      .then(([situation, hand, submitted]) => {
        if (!cancelled) setLoad({ status: 'ready', situation, hand, submitted })
      })
      .catch((err: unknown) => {
        if (!cancelled) setLoad({ status: 'error', message: errorMessage(err) })
      })

    return () => {
      cancelled = true
    }
  }, [room.id, room.round_number, room.current_situation_id, attempt])

  // Timer at 0: ask the server to move on. If our clock runs a bit ahead of the
  // server's, it answers false, so keep asking until the phase changes
  // (then this screen unmounts and the interval is cleared).
  const expired = secondsLeft === 0 && room.phase_ends_at !== null
  useEffect(() => {
    if (!expired) return
    const tryAdvance = () => void advanceIfExpired().catch(() => {}) // a network hiccup: just retry
    tryAdvance()
    const id = setInterval(tryAdvance, EXPIRE_RETRY_MS)
    return () => clearInterval(id)
  }, [expired])

  if (load.status === 'loading') {
    return <LoadingScreen message="Μοιράζουμε τις κάρτες…" />
  }

  if (load.status === 'error') {
    return (
      <div className="screen">
        <StatusLine>Κάτι κόλλησε</StatusLine>
        <div className="screen-body">
          <p className="form-error" role="alert">
            {load.message}
          </p>
        </div>
        <div className="action-bar">
          <Button
            onClick={() => {
              setLoad({ status: 'loading' })
              setAttempt((n) => n + 1)
            }}
          >
            Δοκίμασε ξανά
          </Button>
        </div>
      </div>
    )
  }

  const { situation, hand, submitted } = load

  async function send() {
    if (selectedId === null) return
    const card = hand.find((c) => c.id === selectedId)
    if (!card) return
    setSending(true)
    setNotice(null)
    try {
      await submitCard(card.id)
      setLoad({ status: 'ready', situation, submitted: card, hand: hand.filter((c) => c.id !== card.id) })
    } catch (err) {
      setNotice(errorMessage(err))
    } finally {
      setSending(false)
    }
  }

  const urgent = secondsLeft <= URGENT_SECONDS
  const progress = Math.min(1, secondsLeft / CHOOSE_SECONDS)

  let status: string
  if (submitted) status = 'Στάλθηκε! Περιμένουμε τους άλλους…'
  else if (expired) status = 'Τέλος χρόνου!'
  else status = 'Διάλεξε κάρτα'

  return (
    <div className="screen">
      <StatusLine>
        Γύρος {room.round_number}/{room.total_rounds} · {status}
      </StatusLine>

      <div
        className={`timer ${urgent ? 'timer-urgent' : ''}`}
        role="timer"
        aria-label={`Απομένουν ${secondsLeft} δευτερόλεπτα`}
      >
        <div className="timer-bar" style={{ transform: `scaleX(${progress})` }} />
        <span className="timer-text">{secondsLeft}″</span>
      </div>

      <div className="screen-body">
        <p className="situation">{situation}</p>

        {submitted ? (
          <div className="meme-card meme-card-sent" aria-label="Η κάρτα που έστειλες">
            {submitted.text}
          </div>
        ) : (
          <ul className="hand" aria-label="Οι κάρτες σου">
            {hand.map((card) => (
              <li key={card.id} className="hand-slot">
                <button
                  type="button"
                  className={`meme-card ${card.id === selectedId ? 'meme-card-selected' : ''}`}
                  aria-pressed={card.id === selectedId}
                  disabled={expired || sending}
                  onClick={() => {
                    navigator.vibrate?.(10)
                    setSelectedId(card.id)
                  }}
                >
                  {card.text}
                </button>
              </li>
            ))}
          </ul>
        )}

        {notice && (
          <p className="form-error" role="alert">
            {notice}
          </p>
        )}
      </div>

      <div className="action-bar">
        {submitted ? (
          <p className="action-hint">Οι κάρτες θα φανούν ανώνυμα στην ψηφοφορία.</p>
        ) : expired ? (
          <p className="action-hint">Θα σου μπει μια τυχαία κάρτα.</p>
        ) : (
          <>
            <Button disabled={selectedId === null} pending={sending} onClick={() => void send()}>
              Στείλε
            </Button>
            {selectedId === null && <p className="action-hint">Πάτα μια κάρτα για να τη διαλέξεις</p>}
          </>
        )}
      </div>
    </div>
  )
}
