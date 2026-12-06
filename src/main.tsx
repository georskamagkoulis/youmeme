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
 * Lets the splash (inline in index.html) finish its animation, then fades it out.
 * performance.now() counts from when the page started loading, so on a slow
 * connection we do not wait any extra: the animation has already played.
 */
async function finishSplash(): Promise<void> {
  const splash = document.getElementById('splash')
  if (!splash) return
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches
  if (reduceMotion) return
  const remaining = SPLASH_MS - performance.now()
  if (remaining > 0) await sleep(remaining)
  splash.classList.add('splash-out')
  await sleep(FADE_MS)
}

// render() replaces everything inside #root, so the splash disappears by itself.
void finishSplash().then(() => {
  createRoot(document.getElementById('root')!).render(
    <StrictMode>
      <App />
    </StrictMode>,
  )
})
