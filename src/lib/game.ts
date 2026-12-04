import { supabase } from './supabase'
import type { MemeCard } from './types'

/** Host only. The server checks host, phase and player count; we just call it. */
export async function startGame(totalRounds = 7): Promise<void> {
  const { error } = await supabase.rpc('start_game', { p_total_rounds: totalRounds })
  if (error) throw error
}

/**
 * My unused cards in this room. RLS on `hands` only returns my own rows,
 * so even without a player filter nobody else's cards could come back.
 */
export async function fetchMyHand(roomId: string): Promise<MemeCard[]> {
  const { data, error } = await supabase
    .from('hands')
    .select('card_id, meme_cards (id, text, image_url)')
    .eq('room_id', roomId)
    .eq('used', false)
    .order('dealt_round')
    .order('card_id')
  if (error) throw error
  // Each hand row points to exactly one meme card (many-to-one join).
  return (data as unknown as { meme_cards: MemeCard }[]).map((row) => row.meme_cards)
}

export async function fetchSituation(id: number): Promise<string> {
  const { data, error } = await supabase.from('situation_cards').select('text').eq('id', id).single()
  if (error) throw error
  return (data as { text: string }).text
}
