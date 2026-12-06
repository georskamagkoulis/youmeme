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
- SQL tests in `supabase/tests/`: scoring, rounds, disconnects, dealing, categories (all PASS)
- Per-player dealing: no repeats for the same player, never in two hands (010)
- Image meme cards: 58 images in the public `memes` bucket, image UI on choose/vote/results (011).
  Source files (webp, 600px) live outside the repo in `Documents/Meme_Photos_webp`.
  012 and 059 were left out (jokes about real abuse cases). Blurry low-res: 015, 030, 042, 047.
- Rounds picker (5-10) in the lobby, host only; remembers the last game's choice
- Animations: vote cards flip in one by one (after images preload), round winner pop,
  scores count up with a "+N" badge, final screen crown drop and name pop
- Situation categories (012): Γενικά (61) and Φοιτητές (58) from the developer's files in
  `Documents/ErotiseisMeme` replaced the 30 drafts. Host picks one or both in the lobby.
  Changing a situation = a NEW migration with `update ... where id = ...`.
- Look and feel: the developer's palette (`../LOGOANDCOLORS/youmeme-colors.md`) in
  `src/index.css`, timer seconds box, game top bar with points, situation box, 2-column hand,
  logo + favicon + iPhone home screen icon (cut from `LOGOANDCOLORS/image.jpg`, only ~320px:
  replace with an SVG/large PNG if the developer finds one).

- Vercel: live at https://youmeme-cyan.vercel.app (keep the link private: memes). Vercel's
  `VITE_SUPABASE_ANON_KEY` must be the `sb_publishable_` key, NOT sensitive. Never put an
  `sb_secret_` key in a `VITE_` variable: it ends up in the public JS.
- Web app manifest (installable on Android) and animated splash (logo winks and laughs).
- 013 leave on reopen: refresh keeps you in; reopening leaves an old lobby/finished room, and
  asks "Συνέχεια / Αποχώρηση" for a running game. Accepted for now: a vote for a leaver's card
  is lost without telling the voter.
- Phone QA (mobile-qa, 22 scenarios, 2026-12-07): all passed.

## Next (in this order)
1. **First playtest with friends.** Note what is unclear, slow or not funny; fix one thing per
   commit afterwards.
2. **More meme images** (optional): the deck needs `7 * players + rounds - 1` cards for a full
   game (65 for 8 players / 10 rounds; we have 58). New images go in a NEW migration.

## After the MVP (needs a CLAUDE.md update first)
- **Text mode**, chosen by the host from a menu (images are the default since 2026-12-06).
- **Own or free-to-use images** before any public release (the current memes are fine only
  for a private game among friends).
- **More categories** (e.g. 18+, football): only new rows in `categories` + situations.
- **Meme cards per category**, if ever wanted (now all memes are shared).

## Known limits / notes
- A migration that already ran is never edited: fixes go in a new migration file.
- Locked phones stop heartbeats: after 30s the player is "εκτός" and misses that round's card.
- Test room codes `TST..` would collide with a real room using the same code (very unlikely).
