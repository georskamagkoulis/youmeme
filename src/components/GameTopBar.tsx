interface Props {
  round: number
  totalRounds: number
  points: number // my score
}

/** Top of every in-game screen: the round on the left, my points on the right. */
export function GameTopBar({ round, totalRounds, points }: Props) {
  return (
    <header className="game-top">
      <span className="game-round">
        Γύρος {round}/{totalRounds}
      </span>
      <span className="points-pill" aria-label={`Έχεις ${points} πόντους`}>
        {points} π.
      </span>
    </header>
  )
}
