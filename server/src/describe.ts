// Decides how a book is named. The library's folders are named "Título (Serie N) Autor" by hand
// and are cleaner than the metadata files beside them, which often carry marketing titles,
// "Apellido, Nombre", a genre in place of the author, or text decoded with the wrong alphabet.

export interface Described { title: string; authors: string[]; series: string | null; searchTitle: string }

const str = (v: unknown): string | null => (typeof v === 'string' && v.trim() ? v.trim() : null)

/** Repairs UTF-8 that was read as Latin-1 ("ladrÃ³n" → "ladrón") and removes invisible hyphens. */
export function cleanText(raw: string): string {
  let s = raw
  if (/[ÃÂ][\u0080-¿]/.test(s) && !/[^\u0000-ÿ]/.test(s)) {
    const fixed = Buffer.from(s, 'latin1').toString('utf8')
    if (!fixed.includes('�')) s = fixed
  }
  return s.replace(/­/g, '').replace(/\s+/g, ' ').trim()
}

const calm = (name: string) =>
  name.length > 3 && name === name.toUpperCase() && /\p{L}/u.test(name)
    ? name.toLowerCase().replace(/(^|[\s.\-'’])(\p{L})/gu, (_, a, b) => a + b.toUpperCase())
    : name

/** "Apellido, Nombre" (or "Apellido_ Nombre") → "Nombre Apellido" */
export function displayAuthor(raw: string): string {
  const parts = cleanText(raw).replace(/_/g, ',').split(',').map(s => s.trim())
  return calm(parts.length === 2 && parts[0] && parts[1] ? `${parts[1]} ${parts[0]}` : parts.filter(Boolean).join(', '))
}

const fold = (s: string) =>
  s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().replace(/ø/g, 'o').replace(/['’`´]/g, '').replace(/[^a-z0-9]+/g, ' ').trim()

function distance(a: string, b: string): number {
  let prev = Array.from({ length: b.length + 1 }, (_, i) => i)
  for (let i = 1; i <= a.length; i++) {
    const row = [i]
    for (let j = 1; j <= b.length; j++) row[j] = Math.min(prev[j] + 1, row[j - 1] + 1, prev[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1))
    prev = row
  }
  return prev[b.length]
}
const alike = (a: string, b: string) => !!a && !!b && distance(a, b) <= Math.max(1, Math.floor(b.length * 0.2))

const tidyTitle = (t: string) => t.replace(/\s*\((spanish|english) edition\)/gi, '').trim()

/** "Título (Serie 3)" → title and series; a title made only of brackets is not a title. */
function splitHead(head: string): { title: string; series: string | null } | null {
  const m = head.match(/^(.*\S)\s*\(([^()]+)\)$/)
  const title = (m ? m[1] : head).trim()
  if (!title || /^\(.*\)$/.test(title)) return null
  return { title, series: m ? m[2].trim() : null }
}

export function describeBook(folderName: string, meta: Record<string, unknown>): Described {
  const folder = folderName.replace(/\s+/g, ' ').trim()
  const metaTitle = str(meta.title) ? tidyTitle(cleanText(meta.title as string)) : ''
  const metaAuthors = (Array.isArray(meta.authors) ? meta.authors : []).map(str).filter((a): a is string => !!a).map(displayAuthor).filter(Boolean)
  const firstSeries = Array.isArray(meta.series) ? meta.series[0] : undefined
  const metaSeries = str(firstSeries) ?? (firstSeries && typeof firstSeries === 'object' ? str((firstSeries as { name?: unknown }).name) : null)
  const done = (title: string, authors: string[], series: string | null): Described => ({
    title, authors, series: series ? cleanText(series) : null,
    searchTitle: [...new Set([title, folder, metaTitle].filter(Boolean))].join(' '),
  })

  // 1. An author from the metadata appears at the end of the folder name: split there.
  const words = folder.split(' ')
  for (const author of metaAuthors) {
    const n = author.split(' ').length
    if (n >= words.length) continue
    const tail = words.slice(-n).join(' ')
    if (!alike(fold(tail), fold(author))) continue
    const head = splitHead(words.slice(0, -n).join(' '))
    if (!head) continue
    const mine = new Set(fold(tail).split(' '))
    const others = metaAuthors.filter(a => a !== author && !fold(a).split(' ').some(w => w.length > 1 && mine.has(w)))
    return done(head.title, [tail, ...others], metaSeries ?? head.series)
  }

  // 2. No author to go by, but the folder is plainly "Título (Serie N) Autor".
  const m = folder.match(/^(.*\S)\s*\(([^()]+)\)\s+(\S.*)$/)
  if (m && !m[3].includes('(') && m[3].split(' ').length <= 5) {
    const head = splitHead(m[1])
    if (head && !head.series) return done(head.title, [m[3]], metaSeries ?? m[2].trim())
  }

  // 3. Otherwise the metadata, tidied; the folder name when there is none.
  return done(metaTitle || folder, metaAuthors, metaSeries)
}
