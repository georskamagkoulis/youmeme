import { useCountUp } from '../hooks/useCountUp'

interface Props {
  nickname: string
  score: number // the real score, from the server
  gained: number // points won this round: the count starts at score - gained
  isMe: boolean
}

/** One line of the scoreboard. The score counts up and shows "+N" when it grew. */
export function ScoreRow({ nickname, score, gained, isMe }: Props) {
  // Wait 500ms so eyes go to the winning card first, then the scores move.
  const shown = useCountUp(score, Math.max(0, score - gained), 600, 500)

  return (
    <li className={`score-row ${isMe ? 'score-me' : ''}`}>
      <span className="chip-name">{nickname}</span>
      <span className="score-right">
        {gained > 0 && <span className="score-gain">+{gained}</span>}
        <span className="score-points" aria-label={`${score} πόντοι`}>
          {shown}
        </span>
      </span>
    </li>
  )
}
