---
name: game-state-machine
description: Phases and allowed transitions of a YouMeme game. Use when touching game flow, phases, timers, scoring, rejoining or disconnects.
---

# Game state machine

`lobby -> choose -> vote -> results -> (choose | finished)`

| From | To | When |
|---|---|---|
| lobby | choose | host starts and >= 3 connected players |
| choose | vote | everyone submitted, or the 45s timer ends |
| vote | results | everyone voted, or the 30s timer ends |
| results | choose | auto after 8s (or host taps), if rounds remain |
| results | finished | last round done |
| finished | lobby | host taps "play again" (everything from the last game cleared) |

## Rules
- The phase and `phase_ends_at` live in the `rooms` table. Clients only display them.
- Every transition is done by one database function that first checks the current phase. A wrong or repeated call does nothing and returns an error.
- Timeout without action: no submission means a random card from the player's hand; no vote means no vote.
- Scoring per round: 1 point per vote to the card's owner. Tied top cards each get +1 extra. Cannot vote for your own card.
- Disconnected players are marked inactive, not removed. If fewer than 3 active players remain, pause and show "Περιμένουμε παίκτες".
- Rejoin: the same anonymous session returns to the same room and phase, with the same hand.
- Cards are not repeated in the same game. Hand is refilled to 7 after each round.

## Tests (Vitest, pure logic only)
Scoring with ties, no-vote rounds, voting for self is rejected, transitions from the wrong phase are rejected, timeouts apply the defaults.
