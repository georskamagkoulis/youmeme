import { useState } from 'react'
import { Button } from '../components/Button'
import { ScoreRow } from '../components/ScoreRow'
import { StatusLine } from '../components/StatusLine'
import { playAgain } from '../lib/game'
import { leaveRoom } from '../lib/rooms'
import { errorMessage } from '../lib/errors'
import type { Player, Room } from '../lib/types'

interface Props {
  room: Room
  players: Player[] // final scores, loaded by useLobby
  userId: string
  onLeft: () => void
}

export function FinishedScreen({ room, players, userId, onLeft }: Props) {
  const [busy, setBusy] = useState<'again' | 'leave' | null>(null)
  const [notice, setNotice] = useState<string | null>(null)

  const ranking = [...players].sort((a, b) => b.score - a.score || a.nickname.localeCompare(b.nickname))
  const top = ranking[0]?.score ?? 0
  const winners = ranking.filter((p) => p.score === top)
  const isHost = room.host_player_id === userId

  async function run(kind: 'again' | 'leave') {
    setBusy(kind)
    setNotice(null)
    try {
      if (kind === 'again') {
        await playAgain() // Realtime brings everyone back to the lobby
      } else {
        await leaveRoom()
        onLeft()
      }
    } catch (err) {
      setNotice(errorMessage(err))
      setBusy(null)
    }
  }

  return (
    <div className="screen">
      <StatusLine>Τέλος παιχνιδιού!</StatusLine>

      <div className="screen-body">
        <section className="winner-box" aria-label="Νικητής">
          <span className="winner-crown" aria-hidden="true">
            👑
          </span>
          <span className="winner-name">{winners.map((w) => w.nickname).join(' & ')}</span>
          <span className="field-label">
            {winners.length > 1 ? 'Ισοπαλία' : 'Ο πιο αστείος της βραδιάς'} · {top} πόντοι
          </span>
        </section>

        <ol className="score-list" aria-label="Τελική κατάταξη">
          {ranking.map((p, i) => (
            // From 0 to the final score, after the crown and the name have landed.
            <ScoreRow
              key={p.id}
              nickname={p.nickname}
              score={p.score}
              from={0}
              rank={i + 1}
              delayMs={700}
              isMe={p.id === userId}
            />
          ))}
        </ol>

        {notice && (
          <p className="form-error" role="alert">
            {notice}
          </p>
        )}
      </div>

      <div className="action-bar">
        {isHost ? (
          <Button pending={busy === 'again'} disabled={busy !== null} onClick={() => void run('again')}>
            Παίξε ξανά
          </Button>
        ) : (
          <p className="action-hint">Περιμένουμε τον host για νέο παιχνίδι</p>
        )}
        <Button variant="ghost" pending={busy === 'leave'} disabled={busy !== null} onClick={() => void run('leave')}>
          Φύγε από το δωμάτιο
        </Button>
      </div>
    </div>
  )
}
