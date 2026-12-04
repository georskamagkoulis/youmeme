import { useEffect, useState } from 'react'
import { Button } from '../components/Button'
import { LoadingScreen } from '../components/LoadingScreen'
import { StatusLine } from '../components/StatusLine'
import { useCountdown } from '../hooks/useCountdown'
import { fetchMyHand, fetchSituation } from '../lib/game'
import { errorMessage } from '../lib/errors'
import type { MemeCard, Room } from '../lib/types'

const CHOOSE_SECONDS = 45
const URGENT_SECONDS = 5

type Load =
  | { status: 'loading' }
  | { status: 'ready'; situation: string; hand: MemeCard[] }
  | { status: 'error'; message: string }

export function ChooseScreen({ room }: { room: Room }) {
  const [load, setLoad] = useState<Load>({ status: 'loading' })
  const [attempt, setAttempt] = useState(0) // bump to retry
  const secondsLeft = useCountdown(room.phase_ends_at)

  // Load the situation and my hand for this round. Reloads when a new round starts.
  useEffect(() => {
    let cancelled = false // ignore answers that arrive after we moved on
    const situationId = room.current_situation_id
    if (situationId === null) return

    Promise.all([fetchSituation(situationId), fetchMyHand(room.id)])
      .then(([situation, hand]) => {
        if (!cancelled) setLoad({ status: 'ready', situation, hand })
      })
      .catch((err: unknown) => {
        if (!cancelled) setLoad({ status: 'error', message: errorMessage(err) })
      })

    return () => {
      cancelled = true
    }
  }, [room.id, room.round_number, room.current_situation_id, attempt])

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

  const urgent = secondsLeft <= URGENT_SECONDS
  const progress = Math.min(1, secondsLeft / CHOOSE_SECONDS)

  return (
    <div className="screen">
      <StatusLine>
        Γύρος {room.round_number}/{room.total_rounds} · Διάλεξε κάρτα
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
        <p className="situation">{load.situation}</p>

        <ul className="hand" aria-label="Οι κάρτες σου">
          {load.hand.map((card) => (
            <li key={card.id} className="meme-card">
              {card.text}
            </li>
          ))}
        </ul>
      </div>

      <div className="action-bar">
        <p className="action-hint">Η αποστολή κάρτας έρχεται στο επόμενο βήμα.</p>
      </div>
    </div>
  )
}
