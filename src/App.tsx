import { useCallback, useEffect, useRef, useState } from 'react'
import { Button } from './components/Button'
import { LoadingScreen } from './components/LoadingScreen'
import { StatusLine } from './components/StatusLine'
import { connect } from './lib/auth'
import { fetchRoom, getMyRoomId, isRoomFromThisSession, leaveRoom, rememberRoomForThisSession } from './lib/rooms'
import { errorMessage } from './lib/errors'
import { HomeScreen } from './screens/HomeScreen'
import { LobbyScreen } from './screens/LobbyScreen'
import { ResumeScreen } from './screens/ResumeScreen'
import './App.css'

type View =
  | { kind: 'connecting' }
  | { kind: 'error'; message: string }
  | { kind: 'home'; userId: string; notice?: string } // notice: e.g. "the host removed you"
  | { kind: 'lobby'; userId: string; roomId: string }
  | { kind: 'resume'; userId: string; roomId: string }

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
      const roomId = await getMyRoomId(userId)
      if (!roomId) {
        setView({ kind: 'home', userId })
      } else if (isRoomFromThisSession(roomId)) {
        // Refresh: same session, go straight back to the room.
        setView({ kind: 'lobby', userId, roomId })
      } else {
        // The app was opened again since we were in that room.
        const room = await fetchRoom(roomId)
        const running = room !== null && room.phase !== 'lobby' && room.phase !== 'finished'
        if (running) {
          // A locked phone can close the app by itself: ask, never throw out.
          setView({ kind: 'resume', userId, roomId })
        } else {
          // Old lobby or finished game: leave it quietly.
          await leaveRoom()
          setView({ kind: 'home', userId })
        }
      }
    } catch (err) {
      setView({ kind: 'error', message: errorMessage(err) })
    }
  }, [])

  useEffect(() => {
    if (started.current) return // React StrictMode runs effects twice in dev
    started.current = true
    void start()
  }, [start])

  // Every time we are in a room, mark it as "opened in this session" (see rooms.ts).
  const currentRoomId = view.kind === 'lobby' ? view.roomId : null
  useEffect(() => {
    if (currentRoomId) rememberRoomForThisSession(currentRoomId)
  }, [currentRoomId])

  const userId = view.kind === 'home' || view.kind === 'lobby' || view.kind === 'resume' ? view.userId : null
  const goHome = useCallback(
    (notice?: string) => {
      if (userId) setView({ kind: 'home', userId, notice })
    },
    [userId],
  )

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
          notice={view.notice}
          onEnterRoom={(roomId) => setView({ kind: 'lobby', userId: view.userId, roomId })}
        />
      )
    case 'resume':
      return (
        <ResumeScreen
          onContinue={() => setView({ kind: 'lobby', userId: view.userId, roomId: view.roomId })}
          onLeft={() => goHome()}
        />
      )
    case 'lobby':
      return <LobbyScreen roomId={view.roomId} userId={view.userId} onLeft={goHome} />
  }
}
