---
name: mobile-qa
description: Checklist to test YouMeme on real phones. Use before any playtest and after changes to realtime, rooms or game flow.
---

# Mobile QA checklist

Open the game on 3-4 devices (at least one iPhone and one Android if possible).

**Flow**
- Create room, join with code, start with 3 players, play a full game to the end.
- Wrong or lowercase code gives a clear message.

**Breakage**
- Refresh the page in each phase: the player returns to the same phase and hand.
- Lock the screen for 30s, then unlock.
- Turn on airplane mode for 10s, then off.
- Close the tab and reopen the link.
- A player leaves mid-round: the game continues with 3 or more.
- Two players tap at the same time; double taps on buttons.

**Secrecy**
- Open DevTools, Network tab: in the choose phase no other player's hand or submission is visible.

**Feel**
- Everything readable in a dim room with brightness lowered. Buttons easy to hit with one thumb.
- No scrolling on game screens, no layout jump when the keyboard opens.
- Timer is visible and the last seconds are clearly urgent.

Report as a short list: passed, failed, to fix.
