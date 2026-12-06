const COLOR_COUNT = 8 // --avatar-0 ... --avatar-7 in index.css

/** First letter, capital, without Greek accents: "άκης" -> "Α". */
export function avatarLetter(nickname: string): string {
  const first = [...nickname.trim()][0] ?? '?' // [...] keeps emoji in one piece
  return first.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLocaleUpperCase('el')
}

/**
 * The same nickname always gets the same color (a tiny hash, like Java's
 * String.hashCode()), so friends recognise each other at a glance.
 */
export function avatarColorIndex(nickname: string): number {
  let hash = 0
  for (const ch of nickname.toLocaleLowerCase('el')) {
    hash = (hash * 31 + ch.codePointAt(0)!) | 0 // | 0 keeps it a 32-bit int
  }
  return Math.abs(hash) % COLOR_COUNT
}
