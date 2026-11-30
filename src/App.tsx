import { useCallback, useEffect, useRef, useState } from 'react'
import { supabase } from './lib/supabase'
import './App.css'

type Status =
  | { kind: 'loading' }
  | { kind: 'ok'; userId: string }
  | { kind: 'error'; message: string; detail: string }

function friendlyMessage(detail: string): string {
  const d = detail.toLowerCase()
  if (d.includes('anonymous')) {
    return 'Η ανώνυμη σύνδεση είναι κλειστή στο Supabase. Άνοιξε το Authentication → Sign In / Providers και ενεργοποίησε το «Allow anonymous sign-ins».'
  }
  if (d.includes('fetch') || d.includes('network')) {
    return 'Δεν μπόρεσα να φτάσω στο Supabase. Έλεγξε τη σύνδεσή σου στο internet και το VITE_SUPABASE_URL.'
  }
  if (d.includes('api key') || d.includes('jwt') || d.includes('invalid')) {
    return 'Το κλειδί του Supabase δεν έγινε δεκτό. Έλεγξε το VITE_SUPABASE_ANON_KEY.'
  }
  return 'Κάτι πήγε στραβά στη σύνδεση. Δοκίμασε ξανά σε λίγο.'
}

async function connect(): Promise<string> {
  const { data: sessionData, error: sessionError } = await supabase.auth.getSession()
  if (sessionError) throw sessionError
  if (sessionData.session) return sessionData.session.user.id

  const { data, error } = await supabase.auth.signInAnonymously()
  if (error) throw error
  if (!data.user) throw new Error('Δεν επιστράφηκε χρήστης')
  return data.user.id
}

export default function App() {
  const [status, setStatus] = useState<Status>({ kind: 'loading' })
  const started = useRef(false)

  const run = useCallback(async () => {
    setStatus({ kind: 'loading' })
    try {
      const userId = await connect()
      setStatus({ kind: 'ok', userId })
    } catch (err) {
      const detail = err instanceof Error ? err.message : String(err)
      setStatus({ kind: 'error', message: friendlyMessage(detail), detail })
    }
  }, [])

  useEffect(() => {
    if (started.current) return
    started.current = true
    void run()
  }, [run])

  return (
    <main className="screen">
      <div className="card" role="status" aria-live="polite">
        {status.kind === 'loading' && <p className="muted">Συνδέομαι…</p>}

        {status.kind === 'ok' && (
          <>
            <h1>Συνδέθηκες ✓</h1>
            <p className="muted">User id</p>
            <code className="id">{status.userId}</code>
          </>
        )}

        {status.kind === 'error' && (
          <>
            <h1>Δεν συνδέθηκες</h1>
            <p>{status.message}</p>
            <p className="detail">{status.detail}</p>
            <button type="button" onClick={() => void run()}>
              Δοκίμασε ξανά
            </button>
          </>
        )}
      </div>
    </main>
  )
}
