import { memeImageUrl } from '../lib/game'

interface Props {
  text: string
  imageUrl: string | null
}

/**
 * What a meme card shows: its image, or its text for a text-only card.
 * The text doubles as the image's alt text (screen readers, slow networks).
 */
export function MemeCardFace({ text, imageUrl }: Props) {
  if (!imageUrl) {
    return <span>{text}</span>
  }
  return <img className="meme-img" src={memeImageUrl(imageUrl)} alt={text} decoding="async" draggable={false} />
}
