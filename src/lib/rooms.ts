import { supabase } from './supabase'
import type { Player, Room } from './types'

const ROOM_COLUMNS =
  'id, code, host_player_id, phase, round_number, total_rounds, categories, max_players, game_mode, current_situation_id, current_meme_id, phase_ends_at, paused_seconds'

export async function createRoom(nickname: string): Promise<string> {
  const { data, error } = await supabase.rpc('create_room', { p_nickname: nickname })
  if (error) throw error
  return (data as { room_id: string }[])[0].room_id
}

export async function joinRoom(code: string, nickname: string): Promise<string> {
  const { data, error } = await supabase.rpc('join_room', { p_code: code, p_nickname: nickname })
  if (error) throw error
  return data as string
}

/** Host only, lobby only. The server checks it; the kicked phone goes home via Realtime. */
export async function kickPlayer(playerId: string): Promise<void> {
  const { error } = await supabase.rpc('kick_player', { p_player_id: playerId })
  if (error) throw error
}

export async function leaveRoom(): Promise<void> {
  const { error } = await supabase.rpc('leave_room')
  if (error) throw error
}

/*
 * "Was this room opened in THIS session?"
 * sessionStorage survives a refresh but is wiped when the tab/app is closed.
 * So: refresh -> the mark is still there -> back to the room;
 *     app closed and opened again -> no mark -> we leave the old room.
 */
const SESSION_ROOM_KEY = 'youmeme.sessionRoomId'

export function rememberRoomForThisSession(roomId: string): void {
  sessionStorage.setItem(SESSION_ROOM_KEY, roomId)
}

export function isRoomFromThisSession(roomId: string): boolean {
  return sessionStorage.getItem(SESSION_ROOM_KEY) === roomId
}

/** The room the current user is in, or null. RLS only returns rooms we are a member of. */
export async function getMyRoomId(userId: string): Promise<string | null> {
  const { data, error } = await supabase.from('players').select('room_id').eq('id', userId).maybeSingle()
  if (error) throw error
  return data?.room_id ?? null
}

export async function fetchRoom(roomId: string): Promise<Room | null> {
  const { data, error } = await supabase.from('rooms').select(ROOM_COLUMNS).eq('id', roomId).maybeSingle()
  if (error) throw error
  return data as Room | null
}

export async function fetchPlayers(roomId: string): Promise<Player[]> {
  const { data, error } = await supabase
    .from('players')
    .select('id, room_id, nickname, score, is_active, joined_at')
    .eq('room_id', roomId)
    .order('joined_at')
  if (error) throw error
  return data as Player[]
}
