// Shows the splash only when the app opens, not on every refresh.
// Loaded in <head> of index.html, so it runs BEFORE the first paint (no flash).
// It is a separate file because our CSP (vercel.json) blocks inline scripts.
// sessionStorage survives a refresh but is wiped when the tab/app is closed.
try {
  if (sessionStorage.getItem('youmeme.splashSeen')) {
    document.documentElement.classList.add('splash-seen')
  } else {
    sessionStorage.setItem('youmeme.splashSeen', '1')
  }
} catch {
  // Storage is blocked: just show the splash.
}
