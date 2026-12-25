# Meme Battle (working name)

Greek multiplayer party game for 3-8 friends in the same room. Each player joins a private room from their phone (browser, no install), gets a hand of meme cards, secretly plays one for a funny situation, then everyone votes on the funniest.

## About the developer (read this first)
- The developer is a first-year student. Knows Java and SQL, can read HTML/CSS/JS, is learning TypeScript/React. He wants to UNDERSTAND the code, not just receive it.
- Talk to him in Greek. Keep code, identifiers and comments in English.
- Before writing code for a non-trivial task: propose a short plan (files to touch, why) and wait for OK.
- After each change: explain in 3-6 lines what each new file/function does and why. Compare to Java concepts when it helps.
- When he asks to learn a concept: give prediction exercises ("what will appear if...") and fill-in-the-blank code, with answers at the END. Do not make him write whole classes from scratch.
- Work in small steps. One feature per commit. Never refactor unrelated code.

## Stack
- Frontend: React + TypeScript (strict) + Vite, mobile-first, deployed on Vercel.
- Backend: Supabase (Postgres, Auth, Realtime, RPC/Edge Functions).
- Auth: Supabase anonymous auth. Players pick a nickname, no signup.
- Tests: Vitest for game logic.

## Architecture rules (do not break)
1. **The server is the authority.** Game logic (dealing cards, advancing phases, counting votes, scoring) lives in Postgres functions (RPC) or Edge Functions. The client only calls them and renders state.
2. **Hidden information never reaches other clients.** A player may only read their own hand and, during the choose phase, only their own submission. Submissions become readable by the room only in the reveal/vote phase. Enforce with Row Level Security, not with client-side filtering.
3. **Realtime is for notifications.** Use Supabase Realtime (presence + table changes) to tell clients to refetch or update; the database is the source of truth.
4. **Rejoin must work.** Refresh, locked screen or lost connection must return the player to the same room and phase (store player id via anonymous auth session). Closing the app (or tab) is different: on the next open, a room in lobby/finished is left quietly (start at home); a running game asks "Συνέχεια / Αποχώρηση" (never auto-leave a running game: a locked phone can close the app by itself). The client tells the two apart with a room id mark in `sessionStorage` (kept on refresh, wiped on close).
5. **Every table has RLS enabled.** New migration = new RLS policies in the same migration. Never use the service-role key in client code.
6. Phases only move through the allowed transitions below. Reject anything else in the function.

## Game rules (MVP)
- 3-8 players per room. Host creates a room and gets a 5-character code (uppercase letters and digits, no 0/O/1/I). Others join with the code.
- Host starts the game when at least 3 players are connected.
- Default 7 rounds (host can change 5-10). Each round has one situation card (text).
- Situation categories: Γενικά (`general`), Φοιτητές (`students`), Ποδόσφαιρο (`football`) and 18+ (`adult`). In the lobby the host picks one or more (mixed together); default Γενικά. Every category needs at least 10 situations. Meme cards are shared by all categories.
- A situation is never repeated within a game. After "play again", the next game first uses situations that were not in the previous game (old ones only if the chosen categories run out).
- Each player holds 7 meme cards. In the MVP the cards are meme images chosen by the developer (the text cards stay in the database for a later text mode). After each round the hand is refilled to 7 with random cards from the pool.
- Dealing: a player never gets a card they already held in this game, but another player may get it. A card is never in two hands at the same time (so two identical cards never appear in one vote).
- Choose phase: every player secretly submits exactly one card. Timer 45 seconds; players who miss it get a random card from their hand.
- Reveal phase: all submitted cards shown anonymously at the same time.
- Vote phase: every player votes for one card, but NOT their own. Timer 30 seconds; no vote = no vote.
- Scoring: 1 point per vote received to the card's owner. Ties share the round bonus: +1 extra point to each tied top card owner. Show who played which card only after voting ends.
- After the last round: final leaderboard, option "play again" with the same room.
- Awards on the final screen (both modes, no points, never show who voted for whom; an award without a winner is not shown):
  - Best card / caption of the night: most votes in one round; a tie goes to the earliest round.
  - "Παρεξηγημένη ιδιοφυΐα": most rounds without a vote, at least 2; ties share it. Rounds where nobody voted, or without an entry, do not count.

### Caption mode (Λεζάντα, `rooms.game_mode = 'caption'`)
The host picks the mode in the lobby settings; the default is `classic` (the rules above). Same phases, voting and scoring, except:
- Each round everyone sees the same random meme. No situation, no hands, no categories. A room sees every meme once before any repeats (also across "play again").
- Every player secretly writes one caption, 1-80 characters. Timer 60 seconds. About 2 seconds before it ends, the phone sends what is written so far (the server refuses late ones); nothing written = no entry this round, but the player still votes.
- Fewer than 2 captions: no vote, straight to results, no points.

## Phase state machine
`lobby -> choose -> vote -> results -> (choose | finished)`
- lobby -> choose: host starts, >= 3 connected players.
- choose -> vote: all players submitted OR timer ends.
- choose -> results: caption mode only, fewer than 2 captions.
- vote -> results: all players voted OR timer ends.
- results -> choose: host or auto after 8 seconds, if rounds remain.
- results -> finished: last round done.
- finished -> lobby: host taps "play again" (scores, hands, submissions, votes cleared).
- Disconnected players are marked inactive, not removed. Game continues if >= 3 active players remain; otherwise pause and wait.
- A player may leave in any phase (also mid-game): their row is deleted with their hand, submission and votes; host moves on; then the disconnect rules apply (pause below 3, stop waiting for them).

## Data model (draft, adjust with migrations)
- `rooms` (id, code, host_player_id, phase, round_number, total_rounds, categories text[], game_mode, current_situation_id, current_meme_id, phase_ends_at, created_at)
- `categories` (id text, e.g. 'general', name, sort_order); every `situation_cards` row has a `category_id`
- `players` (id = auth user id, room_id, nickname, score, is_active, joined_at)
- `situation_cards` (id, text) and `meme_cards` (id, text, image_url nullable, deck_id) - seed data in Greek. For image cards, `text` is a short description used as alt text.
- `meme_decks` (id text, e.g. 'ksena', name, sort_order): groups of image cards (`eft_mazi`, `greek_media`, `ksena`). Dealing mixes all decks.
- `hands` (room_id, player_id, card_id, used boolean), primary key (room_id, player_id, card_id)
- `submissions` (room_id, round_number, player_id, card_id or caption)
- `votes` (room_id, round_number, voter_id, submission_id) with unique (room_id, round_number, voter_id) and a check that you cannot vote for your own submission

## Content rules
- Cards are Greek: slang and everyday situations friends recognize. Write them as short, punchy text.
- No hate speech, no targeting real private people.
- Meme images: the developer chose well-known internet memes, many of them stills from films/series. That is accepted for a private game among friends: keep the deployed link private (do not list or advertise it). Before any public release, replace them with own or free-to-use images. Images are resized for phones and stored in Supabase Storage.
- Seed with at least 30 situations and 60 cards before first playtest. The developer curates what is funny; suggestions from Claude are drafts only.

## UI rules
- Mobile first (360px wide minimum), big tap targets, one main action per screen.
- Clear states: waiting, your turn to choose, waiting for others, voting, results.
- Do not make it look like a generic AI template: simple bold typography, a playful but readable palette, consistent spacing.

## Out of scope for MVP
Custom cards, photo upload, GIFs, AI meme generator, game modes other than classic and caption, payments, accounts, chat.

## Definition of done (per feature)
- Works on a real phone, not only desktop.
- Refresh and reconnect tested.
- RLS verified: open the Network tab and confirm other players' hands/submissions are not visible before reveal.
- Game logic covered by Vitest tests where it is pure logic (scoring, ties, phase transitions).
- Short explanation given to the developer (see top).

## Commands (fill in after setup)
- Dev: `npm run dev`
- Test: `npm test`
- Type check: `npx tsc --noEmit`
- Supabase migrations: put in `supabase/migrations/`, one file per change.
- Load/race tests (against the real Supabase, creates anonymous test users): `node --env-file=.env.local loadtest/race.mjs` (also `load.mjs [rooms] [rounds]`, `smoke.mjs`).
