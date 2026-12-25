import { supabase } from './supabase'
import type { Category, GameMode, MemeCard, Room } from './types'

/** Host only. The server checks host, phase, player count, rounds and categories; we just call it. */
export async function startGame(totalRounds: number, categories: string[]): Promise<void> {
  const { error } = await supabase.rpc('start_game', { p_total_rounds: totalRounds, p_categories: categories })
  if (error) throw error
}

/** Host only, in the lobby. The server checks everything; Realtime shows the change to all. */
export async function updateSettings(
  totalRounds: number,
  categories: string[],
  maxPlayers: number,
  gameMode: GameMode,
): Promise<void> {
  const { error } = await supabase.rpc('update_settings', {
    p_total_rounds: totalRounds,
    p_categories: categories,
    p_max_players: maxPlayers,
    p_game_mode: gameMode,
  })
  if (error) throw error
}

/** All situation categories, in the order the lobby shows them. */
export async function fetchCategories(): Promise<Category[]> {
  const { data, error } = await supabase.from('categories').select('id, name').order('sort_order')
  if (error) throw error
  return data as Category[]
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

/**
 * Full URL of a meme image. The database only stores the file name inside the
 * public "memes" bucket; this builds the URL locally (no network request).
 */
export function memeImageUrl(fileName: string): string {
  return supabase.storage.from('memes').getPublicUrl(fileName).data.publicUrl
}

/**
 * Downloads images before they are shown, so the reveal animation turns over
 * real pictures and not empty boxes. Never fails and never waits longer than
 * maxMs: on a slow network the screen opens anyway and images load as usual.
 */
export function preloadImages(urls: string[], maxMs = 2500): Promise<void> {
  const all = Promise.all(
    urls.map(
      (url) =>
        new Promise<void>((resolve) => {
          const img = new Image()
          img.onload = () => resolve()
          img.onerror = () => resolve() // a broken image must not block the game
          img.src = url
        }),
    ),
  )
  const timeout = new Promise<void>((resolve) => setTimeout(resolve, maxMs))
  // race = whichever finishes first: all images, or the time limit.
  return Promise.race([all.then(() => undefined), timeout])
}

export async function fetchSituation(id: number): Promise<string> {
  const { data, error } = await supabase.from('situation_cards').select('text').eq('id', id).single()
  if (error) throw error
  return (data as { text: string }).text
}

export async function fetchMeme(id: number): Promise<MemeCard> {
  const { data, error } = await supabase.from('meme_cards').select('id, text, image_url').eq('id', id).single()
  if (error) throw error
  return data as MemeCard
}

/** What a round is about: a situation (classic) or a meme (caption mode). */
export type Prompt = { kind: 'situation'; text: string } | { kind: 'meme'; meme: MemeCard }

/** The room's current prompt, with its picture already downloaded. null between rounds. */
export async function fetchPrompt(
  room: Pick<Room, 'current_situation_id' | 'current_meme_id'>,
): Promise<Prompt | null> {
  if (room.current_meme_id !== null) {
    const meme = await fetchMeme(room.current_meme_id)
    await preloadImages(meme.image_url ? [memeImageUrl(meme.image_url)] : [])
    return { kind: 'meme', meme }
  }
  if (room.current_situation_id !== null) {
    return { kind: 'situation', text: await fetchSituation(room.current_situation_id) }
  }
  return null
}

/** Caption mode: send my caption for the current round. The server cleans and checks it. */
export async function submitCaption(text: string): Promise<void> {
  const { error } = await supabase.rpc('submit_caption', { p_text: text })
  if (error) throw error
}

/** Play one card from my hand in the current round. */
export async function submitCard(cardId: number): Promise<void> {
  const { error } = await supabase.rpc('submit_card', { p_card_id: cardId })
  if (error) throw error
}

/** What I already sent this round, or null. Needed after a refresh. A caption comes back as `text`, without id and image. */
export async function fetchMySubmission(): Promise<MemeCard | null> {
  const { data, error } = await supabase.rpc('my_submission')
  if (error) throw error
  return (data as MemeCard[])[0] ?? null
}

/**
 * Called when my timer reaches 0. The server checks the time with its own
 * clock, so calling too early is harmless: it just returns false.
 */
export async function advanceIfExpired(): Promise<boolean> {
  const { data, error } = await supabase.rpc('advance_if_expired')
  if (error) throw error
  return data as boolean
}

/** A card or caption shown in the vote phase. Anonymous: only "mine or not" is included. */
export interface VoteOption {
  submissionId: string
  text: string // the caption, or the card's description
  imageUrl: string | null // null for captions
  isMine: boolean
}

/**
 * This round's submitted cards, from public.vote_options() (migrations 018, 023).
 * The server only answers in the vote/results phase, never says who played
 * which card, and keeps the same random order on every phone and reload.
 */
export async function fetchVoteOptions(): Promise<VoteOption[]> {
  const { data, error } = await supabase.rpc('vote_options')
  if (error) throw error
  const rows = data as { submission_id: string; text: string; image_url: string | null; is_mine: boolean }[]
  return rows.map((r) => ({
    submissionId: r.submission_id,
    text: r.text,
    imageUrl: r.image_url,
    isMine: r.is_mine,
  }))
}

export async function castVote(submissionId: string): Promise<void> {
  const { error } = await supabase.rpc('cast_vote', { p_submission_id: submissionId })
  if (error) throw error
}

/** The submission I voted for this round, or null. Needed after a refresh. */
export async function fetchMyVote(): Promise<string | null> {
  const { data, error } = await supabase.rpc('my_vote')
  if (error) throw error
  return (data as string | null) ?? null
}

export interface RoundResult {
  submission_id: string
  card_text: string
  card_image: string | null
  nickname: string
  votes: number
  is_winner: boolean
  is_mine: boolean
}

/** Owners and vote counts. The server only answers after voting has ended. */
export async function fetchRoundResults(): Promise<RoundResult[]> {
  const { data, error } = await supabase.rpc('round_results')
  if (error) throw error
  return data as RoundResult[]
}

/** One award of the final screen. The last five fields are only filled for best_entry. */
export interface GameAward {
  award: 'best_entry' | 'misunderstood'
  nicknames: string[] // several = they share it
  amount: number // best_entry: votes, misunderstood: rounds without a vote
  entry_text: string | null // the caption, or the card's description
  entry_image: string | null // null = the entry is a caption
  situation: string | null // classic mode
  meme_text: string | null // caption mode: the round's meme
  meme_image: string | null
}

/** The awards, with their pictures already downloaded. The server only answers when the game is over. */
export async function fetchGameAwards(): Promise<GameAward[]> {
  const { data, error } = await supabase.rpc('game_awards')
  if (error) throw error
  const awards = data as GameAward[]
  const files = awards.flatMap((a) => [a.entry_image, a.meme_image]).filter((f) => f !== null)
  await preloadImages(files.map(memeImageUrl))
  return awards
}

/** Host only: skip the rest of the results wait (next round, or finish after the last). */
export async function nextRound(): Promise<void> {
  const { error } = await supabase.rpc('next_round')
  if (error) throw error
}

/** Host only: take a finished room back to the lobby for a new game. */
export async function playAgain(): Promise<void> {
  const { error } = await supabase.rpc('play_again')
  if (error) throw error
}

/** "I am still here." Called every 10 seconds by useHeartbeat. */
export async function sendHeartbeat(): Promise<void> {
  const { error } = await supabase.rpc('heartbeat')
  if (error) throw error
}

/** The server's clock in milliseconds (migration 022). Used by useServerClock. */
export async function fetchServerTime(): Promise<number> {
  const { data, error } = await supabase.rpc('server_now')
  if (error) throw error
  return new Date(data as string).getTime()
}

/** Host only, while paused: give up waiting and show the final scores. */
export async function endPausedGame(): Promise<void> {
  const { error } = await supabase.rpc('end_paused_game')
  if (error) throw error
}

export interface RoundProgress {
  done: number // connected players who already played (choose) or voted (vote)
  total: number // connected players
}

/** Only two numbers, never who played what. null outside the choose/vote phases. */
export async function fetchRoundProgress(): Promise<RoundProgress | null> {
  const { data, error } = await supabase.rpc('round_progress')
  if (error) throw error
  const row = (data as RoundProgress[] | null)?.[0]
  return row ?? null
}
