interface Props {
  nickname?: string
  isHost?: boolean
  isMe?: boolean
}

/** One player in the lobby grid. Without a nickname it renders an empty seat. */
export function PlayerChip({ nickname, isHost = false, isMe = false }: Props) {
  if (!nickname) {
    return <li className="chip chip-empty" aria-label="Κενή θέση">?</li>
  }
  return (
    <li className={`chip ${isMe ? 'chip-me' : ''}`}>
      <span className="chip-name">{nickname}</span>
      {isHost && <span className="chip-tag" aria-label="host">👑</span>}
      {isMe && !isHost && <span className="chip-tag">εσύ</span>}
    </li>
  )
}
