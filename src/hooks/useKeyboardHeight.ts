import { useEffect, useState } from 'react'

// Less visible height than this means the on-screen keyboard is open.
const KEYBOARD_MIN_PX = 150

/**
 * The visible height in px while the on-screen keyboard is open, else null.
 * Phones do not shrink the page for the keyboard, they only cover it. The
 * browser's visualViewport tells us how much is really visible, so a screen
 * can shrink itself and keep everything above the keyboard.
 */
export function useKeyboardHeight(): number | null {
  const [height, setHeight] = useState<number | null>(null)

  useEffect(() => {
    const viewport = window.visualViewport
    if (!viewport) return
    const update = () => {
      const open = window.innerHeight - viewport.height > KEYBOARD_MIN_PX
      setHeight(open ? Math.round(viewport.height) : null)
      // iPhones also push the page up to show the input; our screen fits, so undo it.
      if (open) window.scrollTo(0, 0)
    }
    viewport.addEventListener('resize', update)
    return () => viewport.removeEventListener('resize', update)
  }, [])

  return height
}
