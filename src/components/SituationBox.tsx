interface Props {
  text: string
  small?: boolean // smaller text on the vote screen, to leave room for the cards
}

/** The round's situation in a card, with a small "Η κατάσταση" label. */
export function SituationBox({ text, small = false }: Props) {
  return (
    <section className="situation-box" aria-label="Η κατάσταση">
      <span className="field-label">Η κατάσταση</span>
      <p className={`situation ${small ? 'situation-small' : ''}`}>{text}</p>
    </section>
  )
}
