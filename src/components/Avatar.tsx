import { avatarColorIndex, avatarLetter } from '../lib/avatar'

interface Props {
  nickname: string
  size?: 'sm' | 'md'
}

/** A colored circle with the player's first letter. Later it can show a picture. */
export function Avatar({ nickname, size = 'md' }: Props) {
  return (
    <span className={`avatar avatar-${size} avatar-c${avatarColorIndex(nickname)}`} aria-hidden="true">
      {avatarLetter(nickname)}
    </span>
  )
}
