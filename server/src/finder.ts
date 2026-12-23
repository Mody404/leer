import { isSame } from './titles'

// What free catalogues say of a book that lacks something. They are told its title and its author, and nothing else.

export interface Lacking { title: string; authors: string[]; language: string | null }
export interface Found { description?: string; year?: string; cover?: string; source: string }
export type Get = (url: string, most: number) => Promise<Buffer>
/** The catalogue is tired of us, or is not there: it has said nothing about the book. */
export class Busy extends Error {}

const COUNTRY: Record<string, string> = { en: 'us', de: 'de', fr: 'fr', it: 'it', pt: 'pt' }
const COVERS = /^https:\/\/([a-z0-9-]+\.mzstatic\.com|covers\.openlibrary\.org)\//

export const get: Get = async (url, most) => {
  let r: Response
  try { r = await fetch(url, { signal: AbortSignal.timeout(15_000), headers: { 'user-agent': 'Leer/2 (lectura)' } }) } catch { throw new Busy() }
  if (r.status === 403 || r.status === 429 || r.status >= 500) throw new Busy()
  if (!r.ok || !r.body) throw new Error(`${r.status}`)
  const parts: Uint8Array[] = []
  let n = 0
  for await (const c of r.body as any) { n += c.length; if (n > most) throw new Error('demasiado grande'); parts.push(c) }
  return Buffer.concat(parts)
}

export function plain(html: string): string {
  let t = html.replace(/<br\s*\/?>|<\/p>|<\/li>/gi, '\n').replace(/<[^>]+>/g, '')
  for (const [a, b] of [['&nbsp;', ' '], ['&#xa0;', ' '], ['&lt;', '<'], ['&gt;', '>'], ['&quot;', '"'], ['&#39;', "'"], ['&amp;', '&']]) t = t.replaceAll(a, b)
  return t.split('\n').map(l => l.trim()).join('\n').replace(/\n{3,}/g, '\n\n').trim()
}
const json = async (get: Get, url: string) => { const b = await get(url, 4_194_304); try { return JSON.parse(b.toString('utf8')) } catch { throw new Busy() } }

/** Without what follows a colon, a dash or a bracket: catalogues often leave it out. */
const short = (t: string) => t.split(/\s*[:(\[]|\s[-–—]\s|\.\s/)[0].trim()
export async function find(b: Lacking, get: Get): Promise<Found | null> {
  const f = await ask(b, b.title, get), less = short(b.title)
  if (f?.description || less === b.title || less.length < 4) return f
  const g = await ask(b, less, get)
  return g || f ? { ...f, ...g, source: [...new Set([f?.source, g?.source].filter(Boolean))].join(' y ') } : null
}
async function ask(b: Lacking, title: string, get: Get): Promise<Found | null> {
  const author = b.authors[0]
  if (!author || !b.title) return null
  const q = (o: Record<string, string>) => new URLSearchParams(o).toString()
  const [apple, open] = await Promise.all([
    json(get, `https://itunes.apple.com/search?${q({ term: `${title} ${author}`, media: 'ebook', country: COUNTRY[b.language ?? ''] ?? 'es', limit: '8' })}`),
    json(get, `https://openlibrary.org/search.json?${q({ title, author, limit: '8', fields: 'title,author_name,first_publish_year,cover_i,ratings_count' })}`),
  ])
  const list = (x: unknown): any[] => (Array.isArray(x) ? x : [])
  // Several editions: the one most people know.
  const a = list(apple.results).filter(i => isSame(String(i.trackName ?? ''), [String(i.artistName ?? '')], b)).sort((x, y) => (y.userRatingCount ?? 0) - (x.userRatingCount ?? 0))[0]
  const same = list(open.docs).filter(d => isSame(String(d.title ?? ''), list(d.author_name).map(String), b)).sort((x, y) => (y.ratings_count ?? 0) - (x.ratings_count ?? 0))
  const o = same[0], years = same.map(d => Number(d.first_publish_year)).filter(y => y >= 1000 && y <= new Date().getFullYear() + 1), pictured = same.find(d => Number.isInteger(d.cover_i) && d.cover_i > 0)
  const description = a ? plain(String(a.description ?? '')).slice(0, 20_000) : ''
  const art = String(a?.artworkUrl100 ?? '').replace(/\/100x100bb\.(jpg|png)$/, '/800x1200bb.jpg')
  const cover = COVERS.test(art) ? art : pictured ? `https://covers.openlibrary.org/b/id/${pictured.cover_i}-L.jpg?default=false` : undefined
  if (!description && !cover && !years.length) return null
  return {
    ...(description ? { description } : {}), ...(years.length ? { year: String(Math.min(...years)) } : {}), ...(cover ? { cover } : {}),
    source: [a && 'Apple Books', o && 'Open Library'].filter(Boolean).join(' y '),
  }
}
