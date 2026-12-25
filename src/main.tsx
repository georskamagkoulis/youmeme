import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import '@fontsource-variable/commissioner'
import '@fontsource-variable/inter'
import './index.css'
import App from './App.tsx'

/** How long the finished logo stays before the fade. */
const HOLD_MS = 150
const FADE_MS = 250

const sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms))

/**
 * The splash (in index.html, on top of the app) plays its animation, then
 * fades out and is removed. The app already started underneath, so connecting
 * and rejoining happen DURING the animation instead of after it.
 * We wait for the animations themselves, not for a fixed time from page start:
 * if the page arrives late, the animation still plays to its end.
 * On a refresh public/splash-once.js has already hidden it: just remove it.
 */
async function finishSplash(): Promise<void> {
  const splash = document.getElementById('splash')
  if (!splash) return
  const alreadySeen = document.documentElement.classList.contains('splash-seen')
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches
  if (!alreadySeen && !reduceMotion) {
    const animations = splash.getAnimations({ subtree: true })
    await Promise.allSettled(animations.map((a) => a.finished))
    await sleep(HOLD_MS)
    splash.classList.add('splash-out')
    await sleep(FADE_MS)
  }
  splash.remove()
}

// Start the app at once (no waiting for the splash).
createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
void finishSplash()
