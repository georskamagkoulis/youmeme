import { useEffect, useState } from 'react'
import { useChangeFlash } from '../hooks/useChangeFlash'
import type { Player } from '../lib/types'
import { PlayerChip } from './PlayerChip'

interface Props {
  players: Player[]
  hostId: string
  userId: string
  canKick?: boolean // the host sees a "remove" button on every other player
  onKick?: (playerId: string) => Promise<void>
  onInvite?: () => void // given while there is room: shows the "+ Κάλεσε φίλους" tile
}

const JOIN_MS = 2200 // how long "μπήκε! 👋" stays
const LEAVE_MS = 300 // the fade-out, then the row is really gone
const KICK_MS = 550 // the host's "fly out" is a bit longer

/**
 * The lobby's player grid, with small animations:
 * someone joins -> their avatar pops and says "μπήκε! 👋";
 * someone leaves -> their row fades out instead of vanishing;
 * new host -> the crown wobbles; while waiting, an avatar hops now and then (pure CSS).
 */
export function PlayerList({ players, hostId, userId, canKick = false, onKick, onInvite }: Props) {
  // Compare with the last list we saw (during render, React's recommended way).
  const [last, setLast] = useState(players)
  const [joinedIds, setJoinedIds] = useState<string[]>([])
  const [leaving, setLeaving] = useState<Player[]>([])
  // Players THIS host removed: only the host's phone knows it was a kick.
  const [kickedIds, setKickedIds] = useState<string[]>([])
  if (players !== last) {
    const added = players.filter((p) => !last.some((q) => q.id === p.id)).map((p) => p.id)
    const removed = last.filter((p) => !players.some((q) => q.id === p.id))
    setLast(players)
    if (added.length > 0) setJoinedIds((ids) => [...ids, ...added])
    if (removed.length > 0) setLeaving((rows) => [...rows, ...removed])
  }

  // Timers switch the flags off again (setState inside a timer is fine).
  useEffect(() => {
    if (joinedIds.length === 0) return
    const id = setTimeout(() => setJoinedIds([]), JOIN_MS)
    return () => clearTimeout(id)
  }, [joinedIds])

  useEffect(() => {
    if (leaving.length === 0) return
    const wasKick = leaving.some((p) => kickedIds.includes(p.id))
    const id = setTimeout(() => setLeaving([]), wasKick ? KICK_MS : LEAVE_MS)
    return () => clearTimeout(id)
  }, [leaving, kickedIds])

  const crownWobble = useChangeFlash(hostId, 700)

  // Remove a player: the first tap turns ✕ into "Βγάλε;" for 3 seconds, the second removes.
  const [confirmId, setConfirmId] = useState<string | null>(null)
  useEffect(() => {
    if (!confirmId) return
    const id = setTimeout(() => setConfirmId(null), 3000)
    return () => clearTimeout(id)
  }, [confirmId])

  function tapKick(playerId: string) {
    navigator.vibrate?.(10)
    if (confirmId !== playerId) {
      setConfirmId(playerId)
      return
    }
    setConfirmId(null)
    setKickedIds((ids) => [...ids, playerId])
    void onKick?.(playerId)
  }

  return (
    <ul className="player-grid player-grid-lively">
      {players.map((p) => (
        <PlayerChip
          key={p.id}
          nickname={p.nickname}
          isHost={p.id === hostId}
          isMe={p.id === userId}
          inactive={!p.is_active}
          justJoined={joinedIds.includes(p.id)}
          crownWobble={crownWobble && p.id === hostId}
          kick={
            canKick && onKick && p.id !== userId
              ? { confirming: confirmId === p.id, onClick: () => tapKick(p.id) }
              : undefined
          }
        />
      ))}
      {leaving.map((p) => (
        <PlayerChip key={`leaving-${p.id}`} nickname={p.nickname} leaving kicked={kickedIds.includes(p.id)} />
      ))}
      {/* The next free place in the grid: tap it to show the join QR code. */}
      {onInvite && (
        <li className="invite-tile">
          <button type="button" className="invite-btn" onClick={onInvite}>
            <span className="invite-plus" aria-hidden="true">
              +
            </span>
            Κάλεσε φίλους
          </button>
        </li>
      )}
    </ul>
  )
}
