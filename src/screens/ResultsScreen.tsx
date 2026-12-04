import { useEffect, useState } from 'react'
import { Button } from '../components/Button'
import { LoadingScreen } from '../components/LoadingScreen'
import { StatusLine } from '../components/StatusLine'
import { fetchRoundResults } from '../lib/game'
import type { RoundResult } from '../lib/game'
import { errorMessage } from '../lib/errors'
import type { Player, Room } from '../lib/types'

type Load =
  | { status: 'loading' }
  | { status: 'ready'; results: RoundResult[] }
  | { status: 'error'; message: string }

interface Props {
  room: Room
  players: Player[] // already loaded (with fresh scores) by useLobby
  userId: string
}

export function ResultsScreen({ room, players, userId }: Props) {
  const [load, setLoad] = useState<Load>({ status: 'loading' })
  const [attempt, setAttempt] = useState(0)

  useEffect(() => {
    let cancelled = false
    fetchRoundResults()
      .then((results) => {
        if (!cancelled) setLoad({ status: 'ready', results })
      })
      .catch((err: unknown) => {
        if (!cancelled) setLoad({ status: 'error', message: errorMessage(err) })
      })
    return () => {
      cancelled = true
    }
  }, [room.id, room.round_number, attempt])

  if (load.status === 'loading') {
    return <LoadingScreen message="Μετράμε τις ψήφους…" />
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

  const ranking = [...players].sort((a, b) => b.score - a.score || a.nickname.localeCompare(b.nickname))

  return (
    <div className="screen">
      <StatusLine>
        Γύρος {room.round_number}/{room.total_rounds} · Αποτελέσματα
      </StatusLine>

      <div className="screen-body screen-body-top">
        <ul className="result-list" aria-label="Κάρτες του γύρου">
          {load.results.map((r) => (
            <li key={r.submission_id} className={`result-row ${r.is_winner ? 'result-winner' : ''}`}>
              <span className="result-text">{r.card_text}</span>
              <span className="result-meta">
                <span>
                  {r.nickname}
                  {r.is_mine && ' (εσύ)'}
                </span>
                <span className="result-votes">
                  {r.is_winner && '👑 '}
                  {r.votes} {r.votes === 1 ? 'ψήφος' : 'ψήφοι'}
                </span>
              </span>
            </li>
          ))}
        </ul>

        <ol className="score-list" aria-label="Βαθμολογία">
          {ranking.map((p) => (
            <li key={p.id} className={`score-row ${p.id === userId ? 'score-me' : ''}`}>
              <span className="chip-name">{p.nickname}</span>
              <span className="score-points">{p.score}</span>
            </li>
          ))}
        </ol>
      </div>

      <div className="action-bar">
        <p className="action-hint">Ο επόμενος γύρος έρχεται στο επόμενο βήμα.</p>
      </div>
    </div>
  )
}
