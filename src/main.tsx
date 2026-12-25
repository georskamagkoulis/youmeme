import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import '@fontsource-variable/commissioner'
import '@fontsource-variable/inter'
import './index.css'
import App from './App.tsx'

/** How long the splash animation in index.html lasts, counted from page start. */
const SPLASH_MS = 1600
const FADE_MS = 250

const sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms))

/**
 * The splash (in index.html, on top of the app) plays its animation, then
 * fades out and is removed. The app already started underneath, so connecting
 * and rejoining happen DURING the animation instead of after it.
 * performance.now() counts from page start: on a slow connection the animation
 * has already played, so nothing waits any extra.
 * On a refresh public/splash-once.js has already hidden it: just remove it.
 */
async function finishSplash(): Promise<void> {
  const splash = document.getElementById('splash')
  if (!splash) return
  const alreadySeen = document.documentElement.classList.contains('splash-seen')
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches
  if (!alreadySeen && !reduceMotion) {
    const remaining = SPLASH_MS - performance.now()
    if (remaining > 0) await sleep(remaining)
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
