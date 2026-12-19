import { useEffect, useState } from 'react'
import { Button } from '../components/Button'
import { LoadingScreen } from '../components/LoadingScreen'
import { MemeCardFace } from '../components/MemeCardFace'
import { GameTopBar } from '../components/GameTopBar'
import { SituationBox } from '../components/SituationBox'
import { StatusLine } from '../components/StatusLine'
import { StartCountdown } from '../components/StartCountdown'
import { Timer } from '../components/Timer'
import { useAdvanceOnExpire } from '../hooks/useAdvanceOnExpire'
import { useCountdown } from '../hooks/useCountdown'
import { useRoundProgress } from '../hooks/useRoundProgress'
import { fetchMyHand, fetchMySubmission, fetchSituation, submitCard } from '../lib/game'
import { errorMessage } from '../lib/errors'
import type { MemeCard, Player, Room } from '../lib/types'

const CHOOSE_SECONDS = 45

type Load =
  | { status: 'loading' }
  | { status: 'ready'; situation: string; hand: MemeCard[]; submitted: MemeCard | null }
  | { status: 'error'; message: string }

interface Props {
  room: Room
  players: Player[] // for my points in the top bar
  userId: string
  reload: () => Promise<void> // reads the room again (useLobby)
}

export function ChooseScreen({ room, players, userId, reload }: Props) {
  const [load, setLoad] = useState<Load>({ status: 'loading' })
  const [attempt, setAttempt] = useState(0) // bump to retry
  const [selectedId, setSelectedId] = useState<number | null>(null)
  const [sending, setSending] = useState(false)
  const [notice, setNotice] = useState<string | null>(null)
  const secondsLeft = useCountdown(room.phase_ends_at)
  const progress = useRoundProgress(room.phase, room.round_number)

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

  const expired = secondsLeft === 0 && room.phase_ends_at !== null
  useAdvanceOnExpire(expired, reload)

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

  // progress = how many connected players already sent a card (only the numbers).
  const count = progress ? `${progress.done}/${progress.total}` : null
  const left = progress ? Math.max(0, progress.total - progress.done) : 0
  let status: string
  if (submitted && left > 0) status = `Στάλθηκε! Περιμένουμε ${left} ακόμα (${count})`
  else if (submitted) status = 'Στάλθηκε! Περιμένουμε τους άλλους…'
  else if (expired) status = 'Τέλος χρόνου!'
  else if (count) status = `Διάλεξε την κάρτα σου · ${count} έστειλαν`
  else status = 'Διάλεξε την κάρτα σου'

  const myPoints = players.find((p) => p.id === userId)?.score ?? 0

  // Round 1 has 3 extra seconds on the server (migration 016) for "3, 2, 1".
  const countdown = room.round_number === 1 ? Math.max(0, secondsLeft - CHOOSE_SECONDS) : 0

  return (
    <div className="screen screen-game">
      <GameTopBar round={room.round_number} totalRounds={room.total_rounds} points={myPoints} />

      {countdown > 0 && <StartCountdown value={countdown} />}

      <Timer secondsLeft={Math.min(secondsLeft, CHOOSE_SECONDS)} totalSeconds={CHOOSE_SECONDS} />

      <div className="screen-body screen-body-game">
        <SituationBox text={situation} />

        {/* The state line: what you should do now. */}
        <p className="section-label" role="status" aria-live="polite">
          {status}
        </p>

        {submitted ? (
          <div
            className={`meme-card meme-card-sent ${submitted.image_url ? 'meme-card-image' : ''}`}
            aria-label="Η κάρτα που έστειλες"
          >
            <MemeCardFace text={submitted.text} imageUrl={submitted.image_url} />
          </div>
        ) : (
          <ul className="hand" aria-label="Οι κάρτες σου">
            {hand.map((card) => (
              <li key={card.id} className="hand-slot">
                <button
                  type="button"
                  className={`meme-card ${card.image_url ? 'meme-card-image' : ''} ${card.id === selectedId ? 'meme-card-selected' : ''}`}
                  aria-pressed={card.id === selectedId}
                  disabled={expired || sending}
                  onClick={() => {
                    navigator.vibrate?.(10)
                    setSelectedId(card.id)
                  }}
                >
                  <MemeCardFace text={card.text} imageUrl={card.image_url} />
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
