import { Avatar } from './Avatar'

interface Props {
  nickname: string
  isHost?: boolean
  isMe?: boolean
  inactive?: boolean // no heartbeat for 30 seconds (phone locked, no signal…)
  // Lobby animations (all optional, so the pause screen can ignore them):
  justJoined?: boolean // avatar pops in, "μπήκε! 👋" for a moment
  leaving?: boolean // shrinks and fades out, then the lobby removes it
  kicked?: boolean // with leaving: the host removed them, so they fly out instead
  hop?: boolean // a little idle jump, so the waiting room feels alive
  crownWobble?: boolean // the crown shakes when this player just became host
  // Host only: a small "remove" button. First tap asks, second tap removes.
  kick?: { confirming: boolean; onClick: () => void }
}

/** One player in the lobby / pause list: avatar, name and a small tag. */
export function PlayerChip({
  nickname,
  isHost = false,
  isMe = false,
  inactive = false,
  justJoined = false,
  leaving = false,
  kicked = false,
  hop = false,
  crownWobble = false,
  kick,
}: Props) {
  let tag: string | null = null
  if (inactive) tag = 'εκτός'
  else if (isMe) tag = 'εσύ'

  const classes = [
    'player-row',
    isMe && 'player-me',
    inactive && 'player-inactive',
    justJoined && 'player-joined',
    leaving && (kicked ? 'player-kicked' : 'player-leaving'),
    hop && 'player-hop',
  ]
    .filter(Boolean)
    .join(' ')

  return (
    <li className={classes} aria-hidden={leaving || undefined}>
      <Avatar nickname={nickname} />
      <span className="player-text">
        <span className="chip-name">
          {nickname}
          {isHost && (
            <span className={`player-crown ${crownWobble ? 'crown-wobble' : ''}`} aria-label=" (host)">
              {' '}
              👑
            </span>
          )}
        </span>
        {justJoined && !isMe ? (
          <span className="chip-tag join-tag">μπήκε! 👋</span>
        ) : (
          tag && <span className="chip-tag">{tag}</span>
        )}
      </span>
      {kick && (
        <button
          type="button"
          className={`kick-btn ${kick.confirming ? 'kick-confirm' : ''}`}
          aria-label={kick.confirming ? `Σίγουρα; Πάτα ξανά για να βγει ο ${nickname}` : `Βγάλε τον ${nickname}`}
          onClick={kick.onClick}
        >
          {kick.confirming ? 'Βγάλε;' : '✕'}
        </button>
      )}
    </li>
  )
}
