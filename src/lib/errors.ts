// Turns error codes raised by our database functions into friendly Greek text.

const MESSAGES: Record<string, string> = {
  room_not_found: 'Δεν βρήκαμε δωμάτιο με αυτόν τον κωδικό. Τσέκαρέ τον ξανά.',
  room_not_in_lobby: 'Το παιχνίδι σε αυτό το δωμάτιο έχει ήδη ξεκινήσει.',
  room_full: 'Το δωμάτιο είναι γεμάτο.',
  nickname_taken: 'Κάποιος στο δωμάτιο έχει ήδη αυτό το ψευδώνυμο. Διάλεξε άλλο.',
  invalid_nickname: 'Γράψε ένα ψευδώνυμο έως 20 χαρακτήρες.',
  not_authenticated: 'Χάθηκε η σύνδεση. Κάνε ανανέωση της σελίδας.',
  code_generation_failed: 'Δεν βγήκε κωδικός δωματίου. Δοκίμασε ξανά.',
  not_host: 'Μόνο ο host μπορεί να το κάνει αυτό.',
  wrong_phase: 'Το παιχνίδι έχει ήδη προχωρήσει. Κάνε ανανέωση.',
  not_enough_players: 'Χρειαζόμαστε τουλάχιστον 3 ενεργούς παίκτες.',
  invalid_rounds: 'Οι γύροι πρέπει να είναι από 5 έως 10.',
  deck_empty: 'Τελείωσαν οι κάρτες της τράπουλας.',
  cannot_kick_self: 'Δεν μπορείς να βγάλεις τον εαυτό σου. Πάτα «Φύγε».',
  player_not_found: 'Αυτός ο παίκτης δεν είναι πια στο δωμάτιο.',
  invalid_max_players: 'Οι παίκτες πρέπει να είναι από 3 έως 8.',
  too_many_players: 'Στο δωμάτιο είναι ήδη περισσότεροι παίκτες από αυτό το όριο.',
  invalid_categories: 'Διάλεξε τουλάχιστον μία κατηγορία.',
  not_enough_situations: 'Δεν φτάνουν οι καταστάσεις για τόσους γύρους. Βάλε κι άλλη κατηγορία ή λιγότερους γύρους.',
  time_up: 'Τέλος χρόνου!',
  already_submitted: 'Έχεις ήδη στείλει σε αυτόν τον γύρο.',
  invalid_caption: 'Γράψε μια λεζάντα έως 80 χαρακτήρες.',
  invalid_mode: 'Αυτό το παιχνίδι δεν υπάρχει.',
  card_not_in_hand: 'Αυτή η κάρτα δεν είναι πια στο χέρι σου.',
  invalid_submission: 'Αυτή η κάρτα δεν είναι από αυτόν τον γύρο.',
  cannot_vote_own: 'Δεν ψηφίζεις τη δική σου κάρτα, πονηρέ.',
  already_voted: 'Έχεις ήδη ψηφίσει σε αυτόν τον γύρο.',
  paused: 'Το παιχνίδι είναι σε παύση μέχρι να ξαναμπούν παίκτες.',
}

export function errorMessage(err: unknown): string {
  const raw = err instanceof Error ? err.message : typeof err === 'object' && err && 'message' in err ? String(err.message) : String(err)
  if (MESSAGES[raw]) return MESSAGES[raw]
  if (/fetch|network/i.test(raw)) return 'Δεν φτάνουμε στον server. Τσέκαρε το internet σου.'
  return `Κάτι πήγε στραβά. Δοκίμασε ξανά. (${technicalCode(err, raw)})`
}

/**
 * A short technical hint for unknown errors, so a screenshot tells us what broke.
 * Supabase errors usually carry a `code` (e.g. "42501", "anonymous_provider_disabled");
 * otherwise we show the start of the message.
 */
function technicalCode(err: unknown, raw: string): string {
  if (typeof err === 'object' && err && 'code' in err && err.code) return String(err.code)
  const text = raw.trim() || 'άγνωστο'
  return text.length > 60 ? `${text.slice(0, 60)}…` : text
}
