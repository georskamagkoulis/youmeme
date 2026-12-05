# YouMeme roadmap

Last updated: 2026-12-05

## Done
- Rooms, join with code, lobby with realtime player list (migrations 001-002)
- Card decks + hands, draft Greek seed: 30 situations, 60 meme cards (003-004)
- Start game: deal 7 cards, random situation (005)
- Choose phase: submit a card, 45s timer, random card on timeout (006)
- Vote phase: anonymous cards, no self-vote, 30s timer, scoring with tie bonus (007)
- Results (8s) -> next round / finished, "play again" back to lobby (008)
- Disconnects: heartbeats, inactive players, host hand-over, pause below 3 players,
  host can end a paused game, anyone can leave it (009)
- SQL tests in `supabase/tests/`: scoring, rounds, disconnects (all PASS)

## Next (in this order)
1. **Developer's own meme cards** ("αντιφάσεις"). He sends them; they go in a NEW seed
   migration (004 already ran). Also pick favourites from `supabase/seed-drafts/card-candidates.md`.
   The deck needs about `players * (7 + rounds - 1)` cards: 128 for 8 players and 10 rounds.
   With 60 cards, games with many players end early.
2. **Rounds picker (5-10) in the lobby** for the host. The server already accepts `p_total_rounds`.
3. **Look and feel:** logo, colours, animations (reveal flip, winner highlight, score count-up).
   Use the `ui-ux` skill. The developer will bring reference images or apps.
4. **Phone QA** with the `mobile-qa` skill (iPhone + Android, lock screen, refresh),
   then the first playtest with friends.

## After the MVP (needs a CLAUDE.md update first)
- **Image cards vs text-only**, chosen by the host from a menu. `meme_cards.image_url` already
  exists. Images must be our own or free to use: no film/series stills, no brands.
- **Card categories** (e.g. rap). Needs a categories table and a room setting.

## Known limits / notes
- A migration that already ran is never edited: fixes go in a new migration file.
- Locked phones stop heartbeats: after 30s the player is "εκτός" and misses that round's card.
- Test room codes `TST..` would collide with a real room using the same code (very unlikely).
