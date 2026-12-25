# YouMeme roadmap

Last updated: 2026-12-25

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
  asks "Συνέχεια / Αποχώρηση" for a running game.
- Phone QA (mobile-qa, 22 scenarios, 2026-12-07): all passed.
- Lobby redesign (2026-12-07): letter avatars with colors; game settings screen behind a gear
  (rounds, categories, max players 3-8, migration 015); header with room code and icons
  (settings, copy, QR, info); players first; "Επιλογές Παιχνιδιού" box above the buttons;
  "+ Κάλεσε φίλους" tile; join QR (qrcode.react); host can remove a player in the lobby (017);
  lobby animations; slowly drifting background on home and lobby; info button with feedback
  email and short rules.
- 3-2-1 countdown when a game starts: round 1 gets 48s on the server (016).
- Speed: the app starts under the splash, game screens and QR are lazy-loaded (preloaded in
  the lobby), webp logo, idle hop in pure CSS.
- Clear disabled buttons (empty outline); the vote screen reloads when a player leaves and
  asks to vote again if the vote was lost.
- Security review + OWASP Top 10 (2026-12-07): no Critical/High. Fixed: vote cards only via
  `vote_options()` in random order, invisible characters stripped from nicknames (018);
  security headers in `vercel.json` (CSP, no framing, nosniff, referrer, permissions).

- Security headers checked on the live site (2026-12-09): home, lobby, QR, a full round with
  meme images; no CSP errors.
- Rest of the security review (2026-12-09): the lobby reloads only for DELETE events of players
  in our room (`useLobby.ts`, ids kept in a ref: DELETE payloads only carry `old.id`);
  `npm audit fix` (0 vulnerabilities).
- "+ Κάλεσε φίλους" opens the phone's share menu (Web Share API); without one it shows the QR
  and copies the link (2026-12-09). The share menu needs https or http://localhost.

- The leaked `sb_secret_` key was deleted in Supabase by the developer (2026-12-09).

- New situations after "play again" (019, 2026-12-09): the previous game's situations are kept
  in `room_last_situations` and picked last. Meme cards unchanged (58 cards are too few to
  avoid repeats with 4+ players). Test: `supabase/tests/new_situations.sql` (PASS).
- Phone QA again (2026-12-09, 28 scenarios incl. share, QR, kick, two rooms at once): all passed.

- Meme decks (020, 2026-12-17): table `meme_decks` + `meme_cards.deck_id`: Εφτά μαζί (`eft_mazi`,
  061-075), Ελληνικά media (`greek_media`, 076-081), Ξένα memes (`ksena`, the old 58 + 082-090).
  88 image cards now (enough for 8 players / 10 rounds). Dealing unchanged: all decks mixed.
  Source folders: `Documents/MEME_PHOTOS`; webp files 061-090 in `Documents/Meme_Photos_webp`.
- More situations (021, 2026-12-17) from `Documents/erotiseisMEME`: Γενικά 117, Φοιτητές 111,
  new categories Ποδόσφαιρο (`football`, 130) and 18+ (`adult`, 100). Duplicates skipped.
  18+ #53 left out: the PDF has a missing word ("[;]"); add it in a new migration if wanted.
- Load and race tests (2026-12-17, `loadtest/`, plain Node + supabase-js, anon key only):
  - `race.mjs`: 10-30 identical calls at once (join a full room, start, submit, vote, timer
    advances): 9/9 PASS, the server accepts exactly one (room row lock in `lock_my_room`).
  - `load.mjs` 6 rooms x 4 players, 2 rounds: 1170 calls, 0 errors, 25 req/s; p50 568 ms,
    p95 1763 ms. `smoke.mjs` (1 user, no load) showed 11-46 s spikes and a 5 s health check:
    the slow part was the laptop's network, not the server.
    Measured again on 2026-12-25, see below.
  - Every run leaves anonymous users in `auth.users` (race 4, load 4 per room, smoke 1).
- Timers follow the server's clock (022, 2026-12-18): each phone measures its offset with
  `server_now()` (`src/lib/serverClock.ts`), so a phone with a wrong clock shows the right time.
- Vitest is set up (`npm test`); first tests: `src/lib/serverClock.test.ts`.
- The current situation is always shown, also on the results screen (2026-12-19): new screen
  per round, and the room reloads when a timer ends in case a Realtime message was lost.
- Server latency measured (2026-12-25, stable connection): `load.mjs 6 2` PASS: 1293 calls,
  0 errors, 51 req/s, p50 99 ms, p95 293 ms, p99 424 ms (target p95 < 500 ms). The slow run of
  2026-12-17 was the laptop's network. Not covered: Realtime messages and image loading.
- Splash only when the app opens, not on refresh (2026-12-25): `public/splash-once.js` keeps a
  mark in `sessionStorage`.
- Security review before the playtest (2026-12-25): migrations 019-022 and the new client code,
  no findings. It read the code only, not the live database: still check in the Network tab that
  other players' hands and submissions do not appear before the reveal.
- First playtest with friends: done (by 2026-12-25).
- Caption mode "Λεζάντα" (023, 2026-12-25): the host picks Κλασικό / Λεζάντα in the settings;
  everyone gets the same meme, writes a caption (60s, 80 characters), then votes. Rules in
  CLAUDE.md. Screens: `CaptionScreen`, shared `PromptBox` on vote and results. SQL test:
  `supabase/tests/caption_mode.sql` (PASS). Tested on phones by the developer.
- Awards on the final screen (024, 2026-12-25): "Η κάρτα / Η λεζάντα της βραδιάς" and
  "Παρεξηγημένη ιδιοφυΐα" (`game_awards()`, `AwardList`). `submissions.votes_received` keeps each
  entry's votes from the moment its round was scored, so a player who leaves changes nothing for
  the others. SQL test: `supabase/tests/awards.sql` (PASS). Tested on phones by the developer.

## Next (in this order)
1. **Playtest the caption mode with friends.** Fix one thing per commit afterwards.

## Offered, not chosen yet
- A sharper logo (now 320px; needs a ~960px source from the developer).
- More Vitest tests, as prediction / fill-in exercises for the developer (only the server clock
  is covered; scoring, ties and phases are covered by the SQL tests).
- Later security hardening: Supabase Auth CAPTCHA + anonymous sign-in rate limit, a cleanup
  job for abandoned rooms and old anonymous users (room code brute force / table growth);
  a private Realtime channel per room.

## After the MVP (needs a CLAUDE.md update first)
- **Text mode**, chosen by the host from a menu (images are the default since 2026-12-06).
- **Own or free-to-use images** before any public release (the current memes are fine only
  for a private game among friends).
- More categories: done for 18+ and football (021). Others = new rows in `categories` + situations.
- **Meme cards per category or deck picker**, if ever wanted (now all memes are shared; `deck_id`
  from 020 makes this easier).

## Known limits / notes
- Accepted: in caption mode, if only two players wrote and one leaves during the vote, the
  other caption stays alone in the vote (the timer still moves the game on).
- A migration that already ran is never edited: fixes go in a new migration file.
- Locked phones stop heartbeats: after 30s the player is "εκτός" and misses that round's card.
- Test room codes `TST..` would collide with a real room using the same code (very unlikely).
  Codes may only use A-H, J-N, P-Z, 2-9 (no O, I, 0, 1), also in tests.
- Accepted: a second tab with the same login shows a false "Σε έβγαλε ο host".
- Accepted: very rarely two players joining each other's room at the same moment get
  "Κάτι πήγε στραβά (40P01)" (deadlock, retry works).
- The kick fly-out animation is only seen on the host's phone.
