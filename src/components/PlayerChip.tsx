interface Props {
  nickname?: string
  isHost?: boolean
  isMe?: boolean
  inactive?: boolean // no heartbeat for 30 seconds (phone locked, no signal…)
}

/** One player in the lobby grid. Without a nickname it renders an empty seat. */
export function PlayerChip({ nickname, isHost = false, isMe = false, inactive = false }: Props) {
  if (!nickname) {
    return <li className="chip chip-empty" aria-label="Κενή θέση">?</li>
  }
  return (
    <li className={`chip ${isMe ? 'chip-me' : ''} ${inactive ? 'chip-inactive' : ''}`}>
      <span className="chip-name">{nickname}</span>
      {inactive ? (
        <span className="chip-tag">εκτός</span>
      ) : (
        <>
          {isHost && <span className="chip-tag" aria-label="host">👑</span>}
          {isMe && !isHost && <span className="chip-tag">εσύ</span>}
        </>
      )}
    </li>
  )
}
