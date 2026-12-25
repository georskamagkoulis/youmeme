import { useEffect, useRef, useState } from 'react'
import { Button } from '../components/Button'
import { GameTopBar } from '../components/GameTopBar'
import { LoadingScreen } from '../components/LoadingScreen'
import { MemeCardFace } from '../components/MemeCardFace'
import { StartCountdown } from '../components/StartCountdown'
import { StatusLine } from '../components/StatusLine'
import { Timer } from '../components/Timer'
import { useAdvanceOnExpire } from '../hooks/useAdvanceOnExpire'
import { useCountdown } from '../hooks/useCountdown'
import { useKeyboardHeight } from '../hooks/useKeyboardHeight'
import { useRoundProgress } from '../hooks/useRoundProgress'
import { fetchMeme, fetchMySubmission, memeImageUrl, preloadImages, submitCaption } from '../lib/game'
import { errorMessage } from '../lib/errors'
import type { MemeCard, Player, Room } from '../lib/types'
import { MAX_CAPTION } from '../lib/types'

const CAPTION_SECONDS = 60
// The server refuses late captions, so send an unfinished one a bit before the end.
const AUTO_SEND_SECONDS = 2

/*
 * The unfinished caption, kept in sessionStorage so a refresh (or a pause)
 * does not lose it. Saved together with its round: an old one is ignored.
 */
const DRAFT_KEY = 'youmeme.captionDraft'

function loadDraft(round: string): string {
  const saved = sessionStorage.getItem(DRAFT_KEY)
  return saved?.startsWith(`${round}|`) ? saved.slice(round.length + 1) : ''
}

type Load =
  | { status: 'loading' }
  | { status: 'ready'; meme: MemeCard; sent: string | null }
  | { status: 'error'; message: string }

interface Props {
  room: Room
  players: Player[] // for my points in the top bar
  userId: string
  reload: () => Promise<void> // reads the room again (useLobby)
}

/** Choose phase of the caption mode: loads the meme (and my caption, after a refresh). */
export function CaptionScreen(props: Props) {
  const { room, reload } = props
  const [load, setLoad] = useState<Load>({ status: 'loading' })
  const [attempt, setAttempt] = useState(0) // bump to retry
  const secondsLeft = useCountdown(room.phase_ends_at)
  useAdvanceOnExpire(secondsLeft === 0 && room.phase_ends_at !== null, reload)

  useEffect(() => {
    let cancelled = false // ignore answers that arrive after we moved on
    const memeId = room.current_meme_id
    if (memeId === null) return

    Promise.all([
      fetchMeme(memeId).then(async (meme) => {
        await preloadImages(meme.image_url ? [memeImageUrl(meme.image_url)] : [])
        return meme
      }),
      fetchMySubmission(),
    ])
      .then(([meme, mine]) => {
        if (!cancelled) setLoad({ status: 'ready', meme, sent: mine?.text ?? null })
      })
      .catch((err: unknown) => {
        if (!cancelled) setLoad({ status: 'error', message: errorMessage(err) })
      })

    return () => {
      cancelled = true
    }
  }, [room.id, room.round_number, room.current_meme_id, attempt])

  if (load.status === 'loading') {
    return <LoadingScreen message="Διαλέγουμε meme…" />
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

  return <CaptionForm {...props} meme={load.meme} initialSent={load.sent} secondsLeft={secondsLeft} />
}

interface FormProps extends Props {
  meme: MemeCard
  initialSent: string | null // my caption, if I had already sent it
  secondsLeft: number
}

/** The meme with the text box under it. */
function CaptionForm({ room, players, userId, meme, initialSent, secondsLeft }: FormProps) {
  const roundId = `${room.id}-${room.round_number}-${meme.id}`
  const [draft, setDraft] = useState(() => loadDraft(roundId))
  const [sent, setSent] = useState(initialSent)
  const [sending, setSending] = useState(false)
  const [notice, setNotice] = useState<string | null>(null)
  const progress = useRoundProgress(room.phase, room.round_number)
  const keyboardHeight = useKeyboardHeight()
  const autoSent = useRef(false) // the automatic send is tried only once

  const expired = secondsLeft === 0 && room.phase_ends_at !== null
  const empty = draft.trim() === ''

  function change(text: string) {
    setDraft(text)
    sessionStorage.setItem(DRAFT_KEY, `${roundId}|${text}`)
  }

  async function send() {
    if (empty || sending || sent !== null) return
    setSending(true)
    setNotice(null)
    try {
      await submitCaption(draft)
      setSent(draft.trim())
    } catch (err) {
      setNotice(errorMessage(err))
    } finally {
      setSending(false)
    }
  }

  // Time is almost up: send what is written so far.
  const almostOver = room.phase_ends_at !== null && !expired && secondsLeft <= AUTO_SEND_SECONDS
  useEffect(() => {
    if (!almostOver || autoSent.current) return
    autoSent.current = true
    void send()
  })

  // progress = how many connected players already sent a caption (only the numbers).
  const count = progress ? `${progress.done}/${progress.total}` : null
  const left = progress ? Math.max(0, progress.total - progress.done) : 0
  let status: string
  if (sent !== null && left > 0) status = `Στάλθηκε! Περιμένουμε ${left} ακόμα (${count})`
  else if (sent !== null) status = 'Στάλθηκε! Περιμένουμε τους άλλους…'
  else if (expired) status = 'Τέλος χρόνου!'
  else if (count) status = `Γράψε τη λεζάντα σου · ${count} έστειλαν`
  else status = 'Γράψε τη λεζάντα σου'

  const myPoints = players.find((p) => p.id === userId)?.score ?? 0

  // Round 1 has 3 extra seconds on the server (migration 023) for "3, 2, 1".
  const countdown = room.round_number === 1 ? Math.max(0, secondsLeft - CAPTION_SECONDS) : 0

  return (
    <div
      className={`screen screen-game ${keyboardHeight !== null ? 'screen-typing' : ''}`}
      style={keyboardHeight !== null ? { height: keyboardHeight } : undefined}
    >
      <GameTopBar round={room.round_number} totalRounds={room.total_rounds} points={myPoints} />

      {countdown > 0 && <StartCountdown value={countdown} />}

      <Timer secondsLeft={Math.min(secondsLeft, CAPTION_SECONDS)} totalSeconds={CAPTION_SECONDS} />

      <div className="screen-body screen-body-game">
        <div className="meme-box meme-box-big">
          <MemeCardFace text={meme.text} imageUrl={meme.image_url} />
        </div>

        {/* The state line: what you should do now. */}
        <p className="section-label" role="status" aria-live="polite">
          {status}
        </p>

        {sent !== null ? (
          <p className="caption-sent">{sent}</p>
        ) : (
          !expired && (
            <div className="caption-field">
              <textarea
                className="input caption-input"
                aria-label="Η λεζάντα σου"
                placeholder="Όταν…"
                rows={3}
                maxLength={MAX_CAPTION}
                enterKeyHint="send"
                autoComplete="off"
                value={draft}
                readOnly={sending}
                onChange={(e) => change(e.target.value)}
                onKeyDown={(e) => {
                  // Captions are one line: Enter sends (but not while a keyboard is still composing a word).
                  if (e.key !== 'Enter' || e.nativeEvent.isComposing) return
                  e.preventDefault()
                  void send()
                }}
              />
              <span className="caption-count" aria-hidden="true">
                {draft.length}/{MAX_CAPTION}
              </span>
            </div>
          )
        )}

        {notice && (
          <p className="form-error" role="alert">
            {notice}
          </p>
        )}
      </div>

      <div className="action-bar">
        {sent !== null ? (
          <p className="action-hint">Οι λεζάντες θα φανούν ανώνυμα στην ψηφοφορία.</p>
        ) : expired ? (
          <p className="action-hint">Δεν πρόλαβες λεζάντα, αλλά ψηφίζεις κανονικά.</p>
        ) : (
          <Button disabled={empty} pending={sending} onClick={() => void send()}>
            Στείλε
          </Button>
        )}
      </div>
    </div>
  )
}
