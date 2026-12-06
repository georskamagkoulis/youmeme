import { useCountUp } from '../hooks/useCountUp'
import { Avatar } from './Avatar'

interface Props {
  nickname: string
  score: number // the real score, from the server
  from: number // where the count starts (score before this round, or 0)
  gain?: number // shows a "+N" badge when above 0
  rank?: number // shows "1." before the name
  delayMs?: number // wait before counting, so eyes go to the winner first
  isMe: boolean
}

/** One line of a scoreboard. The score counts up from `from` to `score`. */
export function ScoreRow({ nickname, score, from, gain = 0, rank, delayMs = 500, isMe }: Props) {
  const shown = useCountUp(score, Math.min(from, score), 600, delayMs)

  return (
    <li className={`score-row ${isMe ? 'score-me' : ''}`}>
      <span className="score-left">
        {rank !== undefined && <span className="score-rank">{rank}.</span>}
        <Avatar nickname={nickname} size="sm" />
        <span className="chip-name">{nickname}</span>
      </span>
      <span className="score-right">
        {gain > 0 && <span className="score-gain">+{gain}</span>}
        <span className="score-points" aria-label={`${score} πόντοι`}>
          {shown}
        </span>
      </span>
    </li>
  )
}
