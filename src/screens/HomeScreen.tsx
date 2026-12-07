import { useState, type FormEvent } from 'react'
import { Button } from '../components/Button'
import { StatusLine } from '../components/StatusLine'
import { InfoButton } from '../components/InfoButton'
import { createRoom, joinRoom } from '../lib/rooms'
import { errorMessage } from '../lib/errors'

const NICKNAME_KEY = 'youmeme.nickname'
const CODE_LENGTH = 5

function readSavedNickname(): string {
  try {
    return localStorage.getItem(NICKNAME_KEY) ?? ''
  } catch {
    return ''
  }
}

function saveNickname(nickname: string) {
  try {
    localStorage.setItem(NICKNAME_KEY, nickname)
  } catch {
    // private mode etc. - not important
  }
}

/** Keeps only characters a room code can contain (no 0/O/1/I), uppercased. */
function cleanCode(value: string): string {
  return value.toUpperCase().replace(/[^A-HJ-NP-Z2-9]/g, '').slice(0, CODE_LENGTH)
}

interface Props {
  initialCode: string
  notice?: string // shown once on top, e.g. "Σε έβγαλε ο host από το δωμάτιο."
  onEnterRoom: (roomId: string) => void
}

export function HomeScreen({ initialCode, notice, onEnterRoom }: Props) {
  const [nickname, setNickname] = useState(readSavedNickname)
  const [mode, setMode] = useState<'create' | 'join'>(initialCode ? 'join' : 'create')
  const [code, setCode] = useState(() => cleanCode(initialCode))
  const [pending, setPending] = useState(false)
  const [error, setError] = useState<string | null>(null)

  const trimmed = nickname.trim()
  const [focusCode, setFocusCode] = useState(false)
  const canSubmit = trimmed.length > 0 && (mode === 'create' || code.length === CODE_LENGTH)

  // Tell the player why the main button is disabled.
  let missing: string | null = null
  if (trimmed.length === 0) missing = 'Γράψε πρώτα ψευδώνυμο'
  else if (mode === 'join' && code.length !== CODE_LENGTH) missing = `Βάλε τον κωδικό (${CODE_LENGTH} χαρακτήρες)`

  async function handleSubmit(e: FormEvent) {
    e.preventDefault()
    if (!canSubmit || pending) return
    setPending(true)
    setError(null)
    try {
      const roomId = mode === 'create' ? await createRoom(trimmed) : await joinRoom(code, trimmed)
      saveNickname(trimmed)
      onEnterRoom(roomId)
    } catch (err) {
      setError(errorMessage(err))
      setPending(false)
    }
  }

  function switchMode() {
    setMode(mode === 'create' ? 'join' : 'create')
    setFocusCode(mode === 'create') // switching to join: put the cursor in the code field
    setError(null)
  }

  let submitLabel: string
  if (mode === 'create') submitLabel = pending ? 'Φτιάχνω…' : 'Φτιάξε δωμάτιο'
  else submitLabel = pending ? 'Μπαίνω…' : 'Μπες'

  return (
    <form className="screen screen-patterned" onSubmit={handleSubmit} noValidate>
      <div className="top-row">
        <StatusLine>{mode === 'create' ? 'Φτιάξε δωμάτιο για την παρέα' : 'Μπες στο δωμάτιο της παρέας'}</StatusLine>
        <InfoButton />
      </div>

      <div className="screen-body">
        <h1 className="logo">
          <img src="/logo.webp" alt="YouMeme" width={320} height={232} />
        </h1>

        <label className="field">
          <span className="field-label">Το ψευδώνυμό σου</span>
          <input
            className="input"
            value={nickname}
            onChange={(e) => setNickname(e.target.value)}
            maxLength={20}
            autoComplete="nickname"
            autoCapitalize="words"
            enterKeyHint={mode === 'create' ? 'go' : 'next'}
            placeholder="π.χ. Τάκης"
          />
        </label>

        {mode === 'join' && (
          <label className="field">
            <span className="field-label">Κωδικός δωματίου</span>
            <input
              className="input input-code"
              value={code}
              onChange={(e) => setCode(cleanCode(e.target.value))}
              autoFocus={focusCode}
              autoCapitalize="characters"
              autoCorrect="off"
              spellCheck={false}
              autoComplete="off"
              enterKeyHint="go"
              placeholder="ABC23"
              aria-describedby="code-hint"
            />
            <span id="code-hint" className="field-hint">
              5 χαρακτήρες. Τον βλέπει ο host στην οθόνη του.
            </span>
          </label>
        )}

        {notice && !error && (
          <p className="home-notice" role="status">
            {notice}
          </p>
        )}

        {error && (
          <p className="form-error" role="alert">
            {error}
          </p>
        )}
      </div>

      <div className="action-bar">
        <Button type="submit" disabled={!canSubmit} pending={pending}>
          {submitLabel}
        </Button>
        {missing && !pending && <p className="action-hint">{missing}</p>}
        <Button variant="ghost" onClick={switchMode} disabled={pending}>
          {mode === 'create' ? 'Έχω κωδικό' : 'Θέλω να φτιάξω δικό μου'}
        </Button>
      </div>
    </form>
  )
}
