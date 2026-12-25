import { useEffect, useRef, useState } from 'react'
import { useRoundProgress } from '../hooks/useRoundProgress'
import type { CSSProperties } from 'react'
import { Button } from '../components/Button'
import { LoadingScreen } from '../components/LoadingScreen'
import { MemeCardFace } from '../components/MemeCardFace'
import { GameTopBar } from '../components/GameTopBar'
import { PromptBox } from '../components/PromptBox'
import { StatusLine } from '../components/StatusLine'
import { Timer } from '../components/Timer'
import { useAdvanceOnExpire } from '../hooks/useAdvanceOnExpire'
import { useCountdown } from '../hooks/useCountdown'
import {
  castVote,
  fetchMyVote,
  fetchPrompt,
  fetchVoteOptions,
  memeImageUrl,
  preloadImages,
} from '../lib/game'
import type { Prompt, VoteOption } from '../lib/game'
import { errorMessage } from '../lib/errors'
import type { Player, Room } from '../lib/types'

const VOTE_SECONDS = 30

type Load =
  | { status: 'loading' }
  | {
      status: 'ready'
      prompt: Prompt
      options: VoteOption[]
      votedFor: string | null // submission id I voted for
    }
  | { status: 'error'; message: string }

interface Props {
  room: Room
  players: Player[] // for my points in the top bar
  userId: string
  reload: () => Promise<void> // reads the room again (useLobby)
}

export function VoteScreen({ room, players, userId, reload }: Props) {
  const [load, setLoad] = useState<Load>({ status: 'loading' })
  const [attempt, setAttempt] = useState(0)
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const [sending, setSending] = useState(false)
  const [notice, setNotice] = useState<string | null>(null)
  const secondsLeft = useCountdown(room.phase_ends_at)
  const progress = useRoundProgress(room.phase, room.round_number)
  const expired = secondsLeft === 0 && room.phase_ends_at !== null
  useAdvanceOnExpire(expired, reload)

  // When a player leaves, the server deletes their card AND the votes for it.
  // So we reload the cards whenever the list of players changes (ids only,
  // not "active/inactive"), and tell the voter if their vote was one of those.
  const playerIds = players.map((p) => p.id).join(',')
  const votedForRef = useRef<string | null>(null) // my vote as last loaded (no re-render needed)

  useEffect(() => {
    let cancelled = false
    const promptIds = { current_situation_id: room.current_situation_id, current_meme_id: room.current_meme_id }

    Promise.all([
      fetchPrompt(promptIds),
      // Wait for the pictures too, so the cards flip with their images already there.
      fetchVoteOptions().then(async (options) => {
        await preloadImages(options.flatMap((o) => (o.imageUrl ? [memeImageUrl(o.imageUrl)] : [])))
        return options
      }),
      fetchMyVote(),
    ])
      .then(([prompt, options, votedFor]) => {
        if (cancelled || prompt === null) return
        // I had voted, and now the server has no vote from me: the card left with its player.
        if (votedForRef.current !== null && votedFor === null) {
          setNotice('Αυτό που ψήφισες έφυγε μαζί με τον παίκτη του. Ψήφισε ξανά!')
        }
        votedForRef.current = votedFor
        // A card I had picked (not sent yet) may be gone too.
        setSelectedId((id) => (id !== null && options.some((o) => o.submissionId === id) ? id : null))
        setLoad({ status: 'ready', prompt, options, votedFor })
      })
      .catch((err: unknown) => {
        if (!cancelled) setLoad({ status: 'error', message: errorMessage(err) })
      })

    return () => {
      cancelled = true
    }
  }, [room.id, room.round_number, room.current_situation_id, room.current_meme_id, attempt, playerIds])

  if (load.status === 'loading') {
    return <LoadingScreen message={room.game_mode === 'caption' ? 'Ανακατεύουμε τις λεζάντες…' : 'Ανακατεύουμε τις κάρτες…'} />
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

  const current = load

  async function vote() {
    if (selectedId === null) return
    setSending(true)
    setNotice(null)
    try {
      await castVote(selectedId)
      votedForRef.current = selectedId
      setLoad({ ...current, votedFor: selectedId })
    } catch (err) {
      setNotice(errorMessage(err))
    } finally {
      setSending(false)
    }
  }

  const { prompt, options, votedFor } = current
  const captions = prompt.kind === 'meme'
  const question = captions ? 'Ποια είναι η καλύτερη;' : 'Ποιο είναι το πιο αστείο;'
  const locked = votedFor !== null || expired || sending

  // progress = how many connected players already voted (only the numbers).
  const count = progress ? `${progress.done}/${progress.total}` : null
  const left = progress ? Math.max(0, progress.total - progress.done) : 0
  let status: string
  if (votedFor && left > 0) status = `Ψήφισες! Περιμένουμε ${left} ακόμα (${count})`
  else if (votedFor) status = 'Ψήφισες! Περιμένουμε τους άλλους…'
  else if (expired) status = 'Τέλος χρόνου!'
  else if (count) status = `${question} · ${count} ψήφισαν`
  else status = question

  const myPoints = players.find((p) => p.id === userId)?.score ?? 0

  return (
    <div className="screen screen-game">
      <GameTopBar round={room.round_number} totalRounds={room.total_rounds} points={myPoints} />

      <Timer secondsLeft={secondsLeft} totalSeconds={VOTE_SECONDS} />

      <div className="screen-body screen-body-game">
        <PromptBox prompt={prompt} />

        <p className="section-label" role="status" aria-live="polite">
          {status}
        </p>

        <ul className={`vote-list ${captions ? 'vote-list-captions' : ''}`} aria-label={captions ? 'Λεζάντες για ψήφο' : 'Κάρτες για ψήφο'}>
          {options.map((o, index) => {
            const mine = o.isMine // shown but not votable
            const chosen = o.submissionId === (votedFor ?? selectedId)
            return (
              // --i = position in the list: the CSS uses it to flip the cards one after another.
              <li key={o.submissionId} className="vote-reveal" style={{ '--i': index } as CSSProperties}>
                <button
                  type="button"
                  className={`meme-card vote-card ${o.imageUrl ? 'meme-card-image' : ''} ${chosen ? 'meme-card-selected' : ''} ${mine ? 'vote-card-mine' : ''}`}
                  aria-pressed={chosen}
                  disabled={mine || locked}
                  onClick={() => {
                    navigator.vibrate?.(10)
                    setSelectedId(o.submissionId)
                  }}
                >
                  <MemeCardFace text={o.text} imageUrl={o.imageUrl} />
                  {mine && <span className="vote-tag">Η δική σου</span>}
                </button>
              </li>
            )
          })}
        </ul>

        {notice && (
          <p className="form-error" role="alert">
            {notice}
          </p>
        )}
      </div>

      <div className="action-bar">
        {votedFor ? (
          <p className="action-hint">Τα αποτελέσματα βγαίνουν μόλις ψηφίσουν όλοι.</p>
        ) : expired ? (
          <p className="action-hint">Δεν πρόλαβες, αυτή τη φορά χωρίς ψήφο.</p>
        ) : (
          <Button disabled={selectedId === null} pending={sending} onClick={() => void vote()}>
            Ψήφισε
          </Button>
        )}
      </div>
    </div>
  )
}
