# YouMeme roadmap

Last updated: 2026-12-06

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
1. **Image meme cards** (decided 2026-12-06): the developer's 60 meme photos replace the text cards.
   - 010: new dealing rule. A player never gets back a card they held in this game, another
     player may. A card is never in two hands at once. Deck needs `7 * players + rounds - 1`
     cards: 41 for 5 players / 7 rounds, 65 for 8 players / 10 rounds.
   - 011: Storage bucket for the images, image cards seed, only image cards are dealt.
     Choose and vote screens show the image.
2. **Rounds picker (5-10) in the lobby** for the host. The server already accepts `p_total_rounds`.
3. **Look and feel:** logo, colours, animations (reveal flip, winner highlight, score count-up).
   Use the `ui-ux` skill. The developer will bring reference images or apps.
4. **Phone QA** with the `mobile-qa` skill (iPhone + Android, lock screen, refresh),
   then the first playtest with friends.

## After the MVP (needs a CLAUDE.md update first)
- **Text mode**, chosen by the host from a menu (images are the default since 2026-12-06).
- **Own or free-to-use images** before any public release (the current memes are fine only
  for a private game among friends).
- **Card categories** (e.g. rap). Needs a categories table and a room setting.

## Known limits / notes
- A migration that already ran is never edited: fixes go in a new migration file.
- Locked phones stop heartbeats: after 30s the player is "εκτός" and misses that round's card.
- Test room codes `TST..` would collide with a real room using the same code (very unlikely).
