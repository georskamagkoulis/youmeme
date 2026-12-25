import { useEffect, useState } from 'react'
import { AwardList } from '../components/AwardList'
import { Button } from '../components/Button'
import { ScoreRow } from '../components/ScoreRow'
import { StatusLine } from '../components/StatusLine'
import { fetchGameAwards, playAgain } from '../lib/game'
import type { GameAward } from '../lib/game'
import { leaveRoom } from '../lib/rooms'
import { errorMessage } from '../lib/errors'
import type { Player, Room } from '../lib/types'

// On a slow network, show the ranking without the awards after this long.
const AWARDS_WAIT_MS = 3000

interface Props {
  room: Room
  players: Player[] // final scores, loaded by useLobby
  userId: string
  onLeft: () => void
}

export function FinishedScreen({ room, players, userId, onLeft }: Props) {
  const [busy, setBusy] = useState<'again' | 'leave' | null>(null)
  const [notice, setNotice] = useState<string | null>(null)
  const [awards, setAwards] = useState<GameAward[] | null>(null) // null = still loading

  // Loaded when the screen opens, and again when the phone wakes up: it may have
  // slept through a whole new game, and this screen would show the old awards.
  // They are an extra: if they fail to load, the rest works as usual without them.
  useEffect(() => {
    let cancelled = false
    const giveUp = setTimeout(() => setAwards((a) => a ?? []), AWARDS_WAIT_MS)
    const loadAwards = async () => {
      const list = await fetchGameAwards().catch(() => [])
      if (!cancelled) setAwards(list)
    }
    const onVisible = () => {
      if (document.visibilityState === 'visible') void loadAwards()
    }
    void loadAwards()
    document.addEventListener('visibilitychange', onVisible)
    return () => {
      cancelled = true
      clearTimeout(giveUp)
      document.removeEventListener('visibilitychange', onVisible)
    }
  }, [])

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

        {/* Both wait for the awards, so the ranking does not jump down when they arrive. */}
        {awards !== null && (
          <>
            <AwardList awards={awards} />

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
          </>
        )}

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
