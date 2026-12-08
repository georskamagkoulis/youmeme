import { useCallback, useEffect, useRef, useState } from 'react'
import { supabase } from '../lib/supabase'
import { fetchPlayers, fetchRoom } from '../lib/rooms'
import { errorMessage } from '../lib/errors'
import type { Player, Room } from '../lib/types'

type LobbyState =
  | { status: 'loading' }
  | { status: 'ready'; room: Room; players: Player[] }
  | { status: 'gone' } // the room no longer exists or we are no longer in it
  | { status: 'error'; message: string }

/**
 * Loads a room and its players, and reloads them whenever Realtime tells us
 * something changed. Realtime is only a "something changed" signal:
 * the database stays the source of truth.
 */
export function useLobby(roomId: string) {
  const [state, setState] = useState<LobbyState>({ status: 'loading' })
  const requestId = useRef(0)
  // Ids of the players in this room after the last reload (used to filter DELETE events).
  const playerIds = useRef<Set<string>>(new Set())

  const reload = useCallback(async () => {
    const id = ++requestId.current
    try {
      const [room, players] = await Promise.all([fetchRoom(roomId), fetchPlayers(roomId)])
      if (id !== requestId.current) return // a newer reload already started
      playerIds.current = new Set(players.map((p) => p.id))
      setState(room ? { status: 'ready', room, players } : { status: 'gone' })
    } catch (err) {
      if (id !== requestId.current) return
      setState({ status: 'error', message: errorMessage(err) })
    }
  }, [roomId])

  useEffect(() => {
    // Several events can arrive together (e.g. host leaves = delete + update).
    // Wait a moment and reload once.
    let timer: ReturnType<typeof setTimeout> | undefined
    const scheduleReload = () => {
      clearTimeout(timer)
      timer = setTimeout(() => void reload(), 150)
    }

    const channel = supabase
      .channel(`room:${roomId}`)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'players', filter: `room_id=eq.${roomId}` }, scheduleReload)
      // Delete events cannot be filtered by column and only carry the deleted row's
      // primary key (old.id). Listen to all of them, but reload only for players we know.
      .on('postgres_changes', { event: 'DELETE', schema: 'public', table: 'players' }, (payload) => {
        const deletedId = (payload.old as { id?: string }).id
        if (deletedId && playerIds.current.has(deletedId)) scheduleReload()
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'rooms', filter: `id=eq.${roomId}` }, scheduleReload)
      .subscribe((status) => {
        // Also reload when (re)subscribed, to catch anything missed while offline.
        if (status === 'SUBSCRIBED') scheduleReload()
      })

    // Phone screen unlocked or tab back in focus: refresh.
    const onVisible = () => {
      if (document.visibilityState === 'visible') scheduleReload()
    }
    document.addEventListener('visibilitychange', onVisible)

    // First load (does not wait for Realtime, in case Realtime is blocked).
    scheduleReload()

    return () => {
      clearTimeout(timer)
      document.removeEventListener('visibilitychange', onVisible)
      void supabase.removeChannel(channel)
    }
  }, [roomId, reload])

  return { state, reload }
}
