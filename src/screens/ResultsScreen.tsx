import { useEffect, useState } from 'react'
import { Button } from '../components/Button'
import { LoadingScreen } from '../components/LoadingScreen'
import { MemeCardFace } from '../components/MemeCardFace'
import { GameTopBar } from '../components/GameTopBar'
import { StatusLine } from '../components/StatusLine'
import { PromptBox } from '../components/PromptBox'
import { Timer } from '../components/Timer'
import { useAdvanceOnExpire } from '../hooks/useAdvanceOnExpire'
import { useCountdown } from '../hooks/useCountdown'
import { ScoreRow } from '../components/ScoreRow'
import { fetchPrompt, fetchRoundResults, memeImageUrl, nextRound, preloadImages } from '../lib/game'
import type { Prompt, RoundResult } from '../lib/game'
import { errorMessage } from '../lib/errors'
import type { Player, Room } from '../lib/types'

const RESULTS_SECONDS = 8

/**
 * Points each player won this round, by nickname (unique in a room), only to
 * animate the scoreboard. The real scores come from the server; this mirrors
 * its rule in private.begin_results (007): 1 per vote, +1 for a top card.
 */
function pointsThisRound(results: RoundResult[]): Map<string, number> {
  return new Map(results.map((r) => [r.nickname, r.votes + (r.is_winner ? 1 : 0)]))
}

type Load =
  | { status: 'loading' }
  | { status: 'ready'; prompt: Prompt | null; results: RoundResult[] }
  | { status: 'error'; message: string }

interface Props {
  room: Room
  players: Player[] // already loaded (with fresh scores) by useLobby
  userId: string
  reload: () => Promise<void> // reads the room again (useLobby)
}

export function ResultsScreen({ room, players, userId, reload }: Props) {
  const [load, setLoad] = useState<Load>({ status: 'loading' })
  const [attempt, setAttempt] = useState(0)
  const [skipping, setSkipping] = useState(false)
  const [notice, setNotice] = useState<string | null>(null)
  const secondsLeft = useCountdown(room.phase_ends_at)
  // After 8 seconds anyone's phone may ask the server for the next round.
  useAdvanceOnExpire(secondsLeft === 0 && room.phase_ends_at !== null, reload)

  useEffect(() => {
    let cancelled = false
    const promptIds = { current_situation_id: room.current_situation_id, current_meme_id: room.current_meme_id }
    Promise.all([
      // Only a reminder here: if it fails, still show the results without it.
      fetchPrompt(promptIds).catch(() => null),
      fetchRoundResults().then(async (results) => {
        // Same as the vote screen: show the cards with their pictures already there.
        await preloadImages(results.flatMap((r) => (r.card_image ? [memeImageUrl(r.card_image)] : [])))
        return results
      }),
    ])
      .then(([prompt, results]) => {
        if (!cancelled) setLoad({ status: 'ready', prompt, results })
      })
      .catch((err: unknown) => {
        if (!cancelled) setLoad({ status: 'error', message: errorMessage(err) })
      })
    return () => {
      cancelled = true
    }
  }, [room.id, room.round_number, room.current_situation_id, room.current_meme_id, attempt])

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

  const isHost = room.host_player_id === userId
  const lastRound = room.round_number >= room.total_rounds

  async function skip() {
    setSkipping(true)
    setNotice(null)
    try {
      await nextRound() // the room update arrives via Realtime and switches the screen
    } catch (err) {
      // The 8 second timer moved the game on at the same moment: nothing to show.
      if (err instanceof Object && 'message' in err && err.message === 'wrong_phase') return
      setNotice(errorMessage(err))
      setSkipping(false)
    }
  }

  const ranking = [...players].sort((a, b) => b.score - a.score || a.nickname.localeCompare(b.nickname))
  const gained = pointsThisRound(load.results)
  const myPoints = players.find((p) => p.id === userId)?.score ?? 0

  return (
    <div className="screen">
      <GameTopBar round={room.round_number} totalRounds={room.total_rounds} points={myPoints} />

      <Timer secondsLeft={secondsLeft} totalSeconds={RESULTS_SECONDS} />

      <div className="screen-body screen-body-top">
        <p className="section-label" role="status" aria-live="polite">
          Αποτελέσματα γύρου
        </p>

        {load.prompt !== null && <PromptBox prompt={load.prompt} />}

        {/* Fewer than 2 captions: the server skipped the vote (023). */}
        {room.game_mode === 'caption' && load.results.length < 2 && (
          <p className="action-hint">
            {load.results.length === 0
              ? 'Κανείς δεν πρόλαβε λεζάντα. Πάμε παρακάτω!'
              : 'Μόνο μία λεζάντα, οπότε δεν έγινε ψηφοφορία.'}
          </p>
        )}

        <ul className="result-list" aria-label={room.game_mode === 'caption' ? 'Λεζάντες του γύρου' : 'Κάρτες του γύρου'}>
          {load.results.map((r) => (
            <li key={r.submission_id} className={`result-row ${r.is_winner ? 'result-winner' : ''}`}>
              <span className={`result-text ${r.card_image ? 'result-image' : ''}`}>
                <MemeCardFace text={r.card_text} imageUrl={r.card_image} />
              </span>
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
          {ranking.map((p) => {
            const won = gained.get(p.nickname) ?? 0
            return (
              <ScoreRow
                key={p.id}
                nickname={p.nickname}
                score={p.score}
                from={Math.max(0, p.score - won)}
                gain={won}
                isMe={p.id === userId}
              />
            )
          })}
        </ol>

        {notice && (
          <p className="form-error" role="alert">
            {notice}
          </p>
        )}
      </div>

      <div className="action-bar">
        {isHost && (
          <Button pending={skipping} onClick={() => void skip()}>
            {lastRound ? 'Τελική κατάταξη' : 'Επόμενος γύρος'}
          </Button>
        )}
        <p className="action-hint">{lastRound ? 'Τελική κατάταξη σε λίγο…' : 'Ο επόμενος γύρος ξεκινάει σε λίγο…'}</p>
      </div>
    </div>
  )
}
