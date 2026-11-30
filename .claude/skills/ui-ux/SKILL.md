---
name: ui-ux
description: Design and UX rules for YouMeme screens. Use whenever building or changing any UI, component, layout, animation or on-screen text.
---

# YouMeme UI/UX

The game is played on phones, at night, with friends, often loud and a bit tipsy. The screen must be understood in 2 seconds and feel fun to touch. Simple beats clever.

## Rules
1. **One screen, one job.** One main action, one big button. No menus inside the game.
2. **Thumb first.** Primary button at the bottom, at least 56px tall, full width. Tap targets at least 48px.
3. **Always show the state** in one short line at the top: "Διάλεξε κάρτα", "Περιμένουμε τους άλλους (3/5)", "Ψήφισε!". Never leave a blank or frozen screen.
4. **Dark by default.** Dark background, one strong accent color, white text. Good contrast. Rooms are dim.
5. **Few words, big type.** Situation text large and centered. Cards readable without zoom (min 18px). No paragraphs.
6. **Visible timer** as a shrinking bar, not just a number. Turns urgent (color change) in the last 5 seconds.
7. **Every tap answers back:** press effect, selected card lifts and gets an outline, a confirm step that is a single tap ("Στείλε"), plus a light `navigator.vibrate(10)` where supported.
8. **Moments matter:** the reveal flips cards one by one (about 400ms each), the winner gets a short highlight, scores count up. Keep animations under 600ms and respect `prefers-reduced-motion`.
9. **No scrolling on game screens** except the hand of cards (horizontal swipe). Respect safe areas (notch, home bar).
10. **Calm failures.** Loading, error and reconnect states are friendly Greek text ("Ξαναμπαίνεις...") with a retry button.

## Look
- Not a generic AI template: no purple-blue gradient, no stock card-with-shadow grid.
- One accent color, one bold display font for headings and a plain readable font for body. Rounded corners, chunky buttons, playful but clean.
- Consistent spacing scale (4, 8, 16, 24, 32). Reuse a few components (Button, Card, Timer, PlayerChip).

## Greek copy
Casual "εσύ" tone, short, a bit cheeky, never childish. Examples: "Ξεκίνα το παιχνίδι", "Ποιος είναι ο πιο αστείος;", "Έλα, ψήφισε!". No emojis spam: one per screen at most.

## Don'ts
No login screens, onboarding tours, settings pages, popups over the game, or tiny text. If a feature needs explaining, simplify the feature.
