// Mirrors the rows of the database tables (see supabase/migrations).

export type Phase = 'lobby' | 'choose' | 'vote' | 'results' | 'finished'

/** classic = play a card for a situation, caption = write a caption for a shared meme. */
export type GameMode = 'classic' | 'caption'

export const MODE_NAMES: Record<GameMode, string> = { classic: 'Κλασικό', caption: 'Λεζάντα' }

export interface Room {
  id: string
  code: string
  host_player_id: string
  phase: Phase
  round_number: number
  total_rounds: number
  categories: string[] // category ids the host picked, e.g. ['general', 'students']
  max_players: number // 3-8, set by the host in the game settings
  game_mode: GameMode
  current_situation_id: number | null // classic mode only
  current_meme_id: number | null // caption mode only: the meme everyone sees
  phase_ends_at: string | null
  paused_seconds: number | null // not null = paused (fewer than 3 active players)
}

/** A situation category (row of the `categories` table). */
export interface Category {
  id: string
  name: string
}

export interface Player {
  id: string
  room_id: string
  nickname: string
  score: number
  is_active: boolean
  joined_at: string
}

export interface MemeCard {
  id: number
  text: string
  image_url: string | null
}

/** One row of the `hands` table. RLS only ever returns the current user's own rows. */
export interface HandCard {
  room_id: string
  player_id: string
  card_id: number
  used: boolean
  dealt_round: number
}

export const MIN_PLAYERS = 3
export const MAX_PLAYERS = 8

// Same limits as the server check in start_game (and the rooms table).
export const MIN_ROUNDS = 5
export const MAX_ROUNDS = 10

// Same limit as private.clean_caption (migration 023).
export const MAX_CAPTION = 80
