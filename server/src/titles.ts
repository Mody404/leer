/** Without accents, capitals or signs. */
export const fold = (s: string) => (s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? []).join(' ')
/** "Olmo, Marcos" and "Marcos Olmo" are the same person. */
export const people = (names: string[]) => new Set(names.flatMap(n => fold(n).split(' ')).filter(w => w.length > 2))

const VOLUME = /^(.*?\p{L}.*?)[\s,.:;(\-–]*(?:[\s,(](?:libro|book|volumen|vol\.?|tomo|parte|n\.?[ºo°]|núm\.?)\s*|\s+|\s*#\s*)#?(\d{1,2}(?:[.,]\d)?)(?:\s*[\-–/]\s*(\d{1,2}))?\)?$/iu
const ROMAN: Record<string, number> = { II: 2, III: 3, IV: 4, VI: 6, VII: 7, VIII: 8, IX: 9 }
/** "Faros, libro 2" is the second of "Faros"; "Faros 1-3" goes from the first to the third. The same rule as in the apps. */
export function volumeOf(text: string): { name: string; from?: number; to?: number } {
  const t = text.trim(), m = VOLUME.exec(t)
  if (m) { const from = Number(m[2].replace(',', '.')), to = Number(m[3] ?? from); return { name: m[1].replace(/[ ,.:;(\-–#]+$/, ''), from, to: Math.max(from, to) } }
  const at = t.lastIndexOf(' '), n = ROMAN[t.slice(at + 1)]
  return at > 0 && n ? { name: t.slice(0, at).trim(), from: n, to: n } : { name: t }
}
/** Which of its series a book is, when its series or its title says so. */
export function placeOf(b: { series: string | null; title: string }) {
  const s = volumeOf(b.series ?? ''), own = s.from === undefined ? volumeOf(b.title) : s
  return { name: s.name, key: fold(s.name), from: own.from, to: own.to }
}

/** Collections and guides about a book are not the book. */
const BUNDLE = new Set(['pack', 'guia', 'resumen', 'estuche', 'trilogia', 'bilogia', 'saga', 'comic', 'boxset'])
const head = (t: string) => fold(t.split(/[:([]|\.\s/)[0])
/** The same book and by the same person. In doubt, no: another book's cover is worse than none. */
export function isSame(title: string, authors: string[], b: { title: string; authors: string[] }): boolean {
  const mine = people(b.authors), its = people(authors), a = fold(title), z = fold(b.title)
  if (!mine.size || !its.size || !a || !z || title.includes('+')) return false
  if (a.split(' ').some(w => BUNDLE.has(w)) && a !== z) return false
  // One may carry a subtitle that the other leaves out. With two different ones they are two books.
  if (a !== z && !(head(title) === head(b.title) && (a === head(title) || z === head(b.title)))) return false
  return [...mine].filter(w => its.has(w)).length >= Math.min(2, mine.size, its.size)
}
