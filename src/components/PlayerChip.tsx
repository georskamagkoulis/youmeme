import { Avatar } from './Avatar'

interface Props {
  nickname: string
  isHost?: boolean
  isMe?: boolean
  inactive?: boolean // no heartbeat for 30 seconds (phone locked, no signal…)
}

/** One player in the lobby / pause list: avatar, name and a small tag. */
export function PlayerChip({ nickname, isHost = false, isMe = false, inactive = false }: Props) {
  let tag: string | null = null
  if (inactive) tag = 'εκτός'
  else if (isMe) tag = 'εσύ'

  return (
    <li className={`player-row ${isMe ? 'player-me' : ''} ${inactive ? 'player-inactive' : ''}`}>
      <Avatar nickname={nickname} />
      <span className="player-text">
        <span className="chip-name">
          {nickname}
          {isHost && (
            <span className="player-crown" aria-label=" (host)">
              {' '}
              👑
            </span>
          )}
        </span>
        {tag && <span className="chip-tag">{tag}</span>}
      </span>
    </li>
  )
}
