import type { ReactNode } from 'react'

/** The one short line at the top of every screen that says what is going on. */
export function StatusLine({ children }: { children: ReactNode }) {
  return (
    <p className="status-line" role="status" aria-live="polite">
      {children}
    </p>
  )
}
