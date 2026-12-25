import { useState } from 'react'

// Built from two parts so the address is not one plain string in the page
// source (makes life a bit harder for bots that collect emails for spam).
const FEEDBACK_EMAIL = ['georgeskam2007', 'gmail.com'].join('@')

/**
 * The "i" at the top right (home and lobby only, never during a game).
 * Tap it: a small panel with the feedback email and how to play in 3 lines.
 * Tap outside or tap "i" again to close it.
 */
export function InfoButton() {
  const [open, setOpen] = useState(false)

  return (
    <span className="info-wrap">
      <button
        type="button" // inside the home <form>: must not submit it
        className="icon-btn info-btn"
        aria-label="Πληροφορίες και οδηγίες"
        aria-expanded={open}
        aria-controls="info-panel"
        onClick={() => setOpen((o) => !o)}
      >
        i
      </button>

      {open && (
        <>
          {/* Invisible layer behind the panel: a tap anywhere else closes it. */}
          <button type="button" className="info-backdrop" aria-label="Κλείσιμο" onClick={() => setOpen(false)} />
          <div id="info-panel" className="info-panel">
            <p className="info-title">Στείλε μας feedback</p>
            <a className="info-mail" href={`mailto:${FEEDBACK_EMAIL}?subject=YouMeme%20feedback`}>
              {FEEDBACK_EMAIL}
            </a>

            <p className="info-title">Οδηγίες παιχνιδιού</p>
            <ol className="info-rules">
              <li>Κλασικό: βγαίνει μια κατάσταση και διαλέγεις από το χέρι σου το meme που της ταιριάζει.</li>
              <li>Λεζάντα: βγαίνει ένα meme για όλους και γράφεις την πιο αστεία λεζάντα.</li>
              <li>Όλα φαίνονται ανώνυμα: ψήφισε το πιο αστείο (όχι το δικό σου).</li>
              <li>Κάθε ψήφος είναι 1 πόντος. Στο τέλος, ο πιο αστείος της παρέας παίρνει την κορώνα 👑</li>
            </ol>
          </div>
        </>
      )}
    </span>
  )
}
