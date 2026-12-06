import { useState } from 'react'
import { Button } from '../components/Button'
import { PlayerChip } from '../components/PlayerChip'
import { StatusLine } from '../components/StatusLine'
import { endPausedGame } from '../lib/game'
import { leaveRoom } from '../lib/rooms'
import { errorMessage } from '../lib/errors'
import type { Player, Room } from '../lib/types'
import { MIN_PLAYERS } from '../lib/types'

interface Props {
  room: Room
  players: Player[]
  userId: string
  onLeft: () => void
}

/**
 * Shown to everyone while fewer than 3 players are connected. The server froze
 * the timer. If the others never come back, the host can end the game and
 * anyone can leave, so nobody is trapped here.
 */
export function PausedScreen({ room, players, userId, onLeft }: Props) {
  const [busy, setBusy] = useState<'end' | 'leave' | null>(null)
  const [notice, setNotice] = useState<string | null>(null)

  const active = players.filter((p) => p.is_active).length
  const isHost = room.host_player_id === userId

  async function run(kind: 'end' | 'leave') {
    setBusy(kind)
    setNotice(null)
    try {
      if (kind === 'end') {
        await endPausedGame() // Realtime moves everyone to the final scores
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
      <StatusLine>
        Παύση · Περιμένουμε παίκτες ({active}/{MIN_PLAYERS})
      </StatusLine>

      <div className="screen-body">
        <p className="situation">Κάποιοι χάθηκαν…</p>
        <p className="action-hint">Το παιχνίδι συνεχίζει μόλις ξαναμπούν. Ο χρόνος έχει παγώσει.</p>

        <ul className="player-grid" aria-label="Παίκτες">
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

        {notice && (
          <p className="form-error" role="alert">
            {notice}
          </p>
        )}
      </div>

      <div className="action-bar">
        {isHost && (
          <Button variant="secondary" pending={busy === 'end'} disabled={busy !== null} onClick={() => void run('end')}>
            Τέλος παιχνιδιού, δείξε σκορ
          </Button>
        )}
        <Button variant="ghost" pending={busy === 'leave'} disabled={busy !== null} onClick={() => void run('leave')}>
          Φύγε από το δωμάτιο
        </Button>
      </div>
    </div>
  )
}
