import { useState } from 'react'
import { Button } from '../components/Button'
import { StatusLine } from '../components/StatusLine'
import { leaveRoom } from '../lib/rooms'
import { errorMessage } from '../lib/errors'

interface Props {
  onContinue: () => void
  onLeft: () => void
}

/**
 * Shown when the app was opened again (not a refresh) while the player is
 * still in a game that is running. A locked phone can close the app by itself,
 * so we never throw the player out of a running game without asking.
 */
export function ResumeScreen({ onContinue, onLeft }: Props) {
  const [leaving, setLeaving] = useState(false)
  const [notice, setNotice] = useState<string | null>(null)

  async function leave() {
    setLeaving(true)
    setNotice(null)
    try {
      await leaveRoom()
      onLeft()
    } catch (err) {
      setNotice(errorMessage(err))
      setLeaving(false)
    }
  }

  return (
    <div className="screen">
      <StatusLine>Είσαι σε παιχνίδι που τρέχει</StatusLine>

      <div className="screen-body">
        <p className="situation">Συνεχίζεις ή φεύγεις;</p>
        <p className="action-hint">Αν φύγεις, χάνεις τους πόντους σου και δεν μπορείς να ξαναμπείς σε αυτό το παιχνίδι.</p>

        {notice && (
          <p className="form-error" role="alert">
            {notice}
          </p>
        )}
      </div>

      <div className="action-bar">
        <Button disabled={leaving} onClick={onContinue}>
          Συνέχεια
        </Button>
        <Button variant="ghost" pending={leaving} onClick={() => void leave()}>
          Αποχώρηση
        </Button>
      </div>
    </div>
  )
}
