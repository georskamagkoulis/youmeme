import { useCallback, useEffect, useRef, useState } from 'react'
import { Button } from './components/Button'
import { LoadingScreen } from './components/LoadingScreen'
import { StatusLine } from './components/StatusLine'
import { connect } from './lib/auth'
import { getMyRoomId } from './lib/rooms'
import { errorMessage } from './lib/errors'
import { HomeScreen } from './screens/HomeScreen'
import { LobbyScreen } from './screens/LobbyScreen'
import './App.css'

type View =
  | { kind: 'connecting' }
  | { kind: 'error'; message: string }
  | { kind: 'home'; userId: string }
  | { kind: 'lobby'; userId: string; roomId: string }

/** Reads ?room=CODE from an invite link once, then removes it from the address bar. */
function takeInviteCode(): string {
  const params = new URLSearchParams(window.location.search)
  const code = params.get('room') ?? ''
  if (code) window.history.replaceState(null, '', window.location.pathname)
  return code
}

export default function App() {
  const [view, setView] = useState<View>({ kind: 'connecting' })
  const [inviteCode] = useState(takeInviteCode)
  const started = useRef(false)

  const start = useCallback(async () => {
    setView({ kind: 'connecting' })
    try {
      const userId = await connect()
      // Refresh / rejoin: if we are already in a room, go straight back to it.
      const roomId = await getMyRoomId(userId)
      setView(roomId ? { kind: 'lobby', userId, roomId } : { kind: 'home', userId })
    } catch (err) {
      setView({ kind: 'error', message: errorMessage(err) })
    }
  }, [])

  useEffect(() => {
    if (started.current) return // React StrictMode runs effects twice in dev
    started.current = true
    void start()
  }, [start])

  const userId = view.kind === 'home' || view.kind === 'lobby' ? view.userId : null
  const goHome = useCallback(() => {
    if (userId) setView({ kind: 'home', userId })
  }, [userId])

  switch (view.kind) {
    case 'connecting':
      return <LoadingScreen message="Συνδεόμαστε…" />
    case 'error':
      return (
        <div className="screen">
          <StatusLine>Δεν συνδεθήκαμε</StatusLine>
          <div className="screen-body">
            <p className="form-error" role="alert">
              {view.message}
            </p>
          </div>
          <div className="action-bar">
            <Button onClick={() => void start()}>Δοκίμασε ξανά</Button>
          </div>
        </div>
      )
    case 'home':
      return (
        <HomeScreen
          initialCode={inviteCode}
          onEnterRoom={(roomId) => setView({ kind: 'lobby', userId: view.userId, roomId })}
        />
      )
    case 'lobby':
      return <LobbyScreen roomId={view.roomId} userId={view.userId} onLeft={goHome} />
  }
}
