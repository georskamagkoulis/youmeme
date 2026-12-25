import type { Prompt } from '../lib/game'
import { MemeCardFace } from './MemeCardFace'
import { SituationBox } from './SituationBox'

interface Props {
  prompt: Prompt
}

/** What the round is about, on the vote and results screens: the situation, or the meme everyone captioned. */
export function PromptBox({ prompt }: Props) {
  if (prompt.kind === 'situation') return <SituationBox text={prompt.text} small />
  return (
    <div className="meme-box">
      <MemeCardFace text={prompt.meme.text} imageUrl={prompt.meme.image_url} />
    </div>
  )
}
