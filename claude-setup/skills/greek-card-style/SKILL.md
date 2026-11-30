---
name: greek-card-style
description: Style and limits for YouMeme's Greek situation and meme cards. Use when writing, editing or seeding cards.
---

# Greek card style

- **Situation cards:** a short everyday moment friends recognize, one line. Example style: "Όταν λες ότι θα φύγεις νωρίς από το πάρτι". 
- **Meme cards (MVP, text-only):** a short reaction or absurd line, max about 12 words, that can fit many situations in different funny ways. Mix the dry, the dramatic and the absurd.
- Natural Greek slang and everyday words. Don't force old or out-of-date slang.
- Variety: nights out, uni, army, parents, exams, dating, group chats, football, summer, the island.
- Each card must work without an image or outside knowledge.

## Limits
- No hate speech, no jokes about disability, race, religion, or tragedies.
- No real private people or named individuals. No copyrighted images, film/series stills or brand logos in the MVP.
- Spicy is fine, cruel is not. When in doubt, cut it.

## Format
Seed files as simple JSON or SQL inserts: `situations` and `meme_cards` with an `id` and `text`. Claude can draft candidates, but the developer decides what is funny. Always give at least 3x more drafts than needed, so he can pick the best.
