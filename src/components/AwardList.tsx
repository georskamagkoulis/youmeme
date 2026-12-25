import type { GameAward } from '../lib/game'
import { MemeCardFace } from './MemeCardFace'

interface Props {
  awards: GameAward[] // only awards somebody won
}

/** The awards on the final screen (rules in migration 024). No awards = shows nothing. */
export function AwardList({ awards }: Props) {
  if (awards.length === 0) return null
  return (
    <ul className="award-list" aria-label="Βραβεία">
      {awards.map((a) => (
        <li key={a.award} className="result-row award">
          {a.award === 'best_entry' ? <BestEntry award={a} /> : <Misunderstood award={a} />}
        </li>
      ))}
    </ul>
  )
}

/** Classic: the situation and the card played for it. Caption mode: the meme and its caption. */
function BestEntry({ award }: { award: GameAward }) {
  const isCaption = award.entry_image === null
  return (
    <>
      <span className="award-title">{isCaption ? 'Η λεζάντα της βραδιάς' : 'Η κάρτα της βραδιάς'}</span>
      {award.situation !== null && <p className="award-text">{award.situation}</p>}
      {award.entry_image !== null && (
        <div className="meme-box">
          <MemeCardFace text={award.entry_text ?? ''} imageUrl={award.entry_image} />
        </div>
      )}
      {isCaption && award.meme_image !== null && (
        <div className="meme-box">
          <MemeCardFace text={award.meme_text ?? ''} imageUrl={award.meme_image} />
        </div>
      )}
      {isCaption && <p className="award-text">{award.entry_text}</p>}
      <span className="result-meta">
        <span>{award.nicknames[0]}</span>
        <span>
          {award.amount} {award.amount === 1 ? 'ψήφος' : 'ψήφοι'}
        </span>
      </span>
    </>
  )
}

function Misunderstood({ award }: { award: GameAward }) {
  return (
    <>
      <span className="award-title">Παρεξηγημένη ιδιοφυΐα</span>
      <p className="award-text">{award.nicknames.join(' & ')}</p>
      <span className="result-meta">{award.amount} γύροι χωρίς ούτε μία ψήφο</span>
    </>
  )
}
