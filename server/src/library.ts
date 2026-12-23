import { closeSync, existsSync, fstatSync, openSync, readSync } from 'node:fs'
import { join, posix } from 'node:path'
import type Database from 'better-sqlite3'
import { cleanText, displayAuthor } from './describe'
import { Zip } from './zip'

/** What `books.missing` holds: 0 there, 1 gone from its folder, 2 put away by whoever runs the library. */
export const HIDDEN = 2
/** Paths that start like this are in Leer's own folder: the library's is never written to. */
export const SENT = '@libros/', REPLACED = '@cambiados/'

export const bookFile = (booksDir: string, dataDir: string, path: string) => (path.startsWith('@') ? join(dataDir, path.slice(1)) : join(booksDir, path))
export function ownCover(dataDir: string, id: string): string | null {
  const file = join(dataDir, 'portadas', `${id}.jpg`)
  return existsSync(file) ? file : null
}

/** One line in the list of who did what. */
export const note = (db: Database.Database, user: number, action: string, detail: string) =>
  db.prepare('insert into admin_log(user_id, action, detail, at) values (?,?,?,?)').run(user, action, detail, Date.now())
/** What comes in an address, once: the same name twice arrives as a list. */
export const first = (q: unknown): Record<string, string | undefined> => Object.fromEntries(Object.entries(q as Record<string, string | string[]>).map(([k, v]) => [k, Array.isArray(v) ? v[0] : v]))
export const pageOf = (p: string | undefined) => Math.min(1e6, Math.max(0, Math.floor(Number(p)) || 0))

export interface Fields { title?: string; authors?: string[]; series?: string | null; category?: string; description?: string | null; language?: string | null; year?: string | null }
/** The columns those corrections change. */
export function corrected(b: { title: string; search_title?: string }, f: Fields): Record<string, unknown> {
  const out: Record<string, unknown> = {}
  for (const k of ['title', 'series', 'category', 'description', 'language', 'year'] as const) if (f[k] !== undefined) out[k] = f[k]
  if (f.authors) { out.authors = JSON.stringify(f.authors); out.author_sort = f.authors.join(' & ') }
  // Still found by its old name.
  if (f.title) out.search_title = [...new Set([f.title, b.search_title ?? b.title])].join(' ')
  return out
}

const entities: Record<string, string> = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" }
const plain = (s: string) => cleanText(s.replace(/<!\[CDATA\[|\]\]>/g, '').replace(/<[^>]+>/g, ' ')
  .replace(/&(#x?[0-9a-f]+|\w+);/gi, (all, c: string) => {
    if (c[0] !== '#') return entities[c.toLowerCase()] ?? all
    const n = c[1].toLowerCase() === 'x' ? parseInt(c.slice(2), 16) : parseInt(c.slice(1), 10)
    return n > 0 && n < 0x110000 ? String.fromCodePoint(n) : ' '
  }).replace(/<[^>]+>/g, ' '))
const attr = (tag: string, name: string) => plain(new RegExp(`\\s${name}\\s*=\\s*["']([^"']*)["']`, 'i').exec(tag)?.[1] ?? '')

/** The index of a book is text: one of more than this is not one. */
const INDEX_MOST = 8 * 1_048_576
export interface Inside { title?: string; authors: string[]; description?: string; language?: string; year?: string; series?: string; cover?: Buffer }

/** What an epub says about itself. Throws, with the reason in plain words, when it could not be read. */
export function lookInside(file: string): Inside {
  let zip: Zip
  try { zip = new Zip(file) } catch { throw new Error('El archivo está incompleto o dañado') }
  try {
    let opf: string, base: string
    try {
      const path = attr(/<rootfile\s[^>]*>/i.exec(zip.read('META-INF/container.xml', INDEX_MOST).toString('utf8'))?.[0] ?? '', 'full-path')
      opf = zip.read(path, INDEX_MOST).toString('utf8'); base = posix.dirname(path)
    } catch { throw new Error('No es un epub válido: le falta el índice') }
    const all = (tag: string) => [...opf.matchAll(new RegExp(`<(?:dc:)?${tag}(?:\\s[^>]*)?>([\\s\\S]*?)</(?:dc:)?${tag}>`, 'gi'))].map(m => plain(m[1])).filter(Boolean)
    const metas = [...opf.matchAll(/<meta\s[^>]*>/gi)].map(m => m[0]), items = [...opf.matchAll(/<(?:opf:)?item\s[^>]*>/gi)].map(m => m[0])
    const at = (href: string) => { try { return posix.normalize(posix.join(base, decodeURIComponent(href.split('#')[0]))) } catch { return href } }
    // Every chapter it announces has to be there.
    const byId = new Map(items.map(i => [attr(i, 'id'), at(attr(i, 'href'))]))
    const spine = [...opf.matchAll(/<(?:opf:)?itemref\s[^>]*>/gi)].map(m => byId.get(attr(m[0], 'idref'))).filter((p): p is string => !!p)
    if (!spine.length) throw new Error('No tiene capítulos')
    if (spine.every(p => !zip.entries.has(p))) throw new Error('Le faltan los capítulos')
    if (zip.entries.has('META-INF/encryption.xml') && zip.entries.has('META-INF/rights.xml')) throw new Error('Está protegido y no se puede abrir')
    const named = (n: string) => metas.find(m => attr(m, 'name') === n)
    const pic = items.find(i => /(^|\s)cover-image(\s|$)/.test(attr(i, 'properties'))) ?? items.find(i => attr(i, 'id') === (named('cover') ? attr(named('cover')!, 'content') : '\0'))
    let cover: Buffer | undefined
    if (pic && /^image\/(jpe?g|png|webp)$/i.test(attr(pic, 'media-type'))) { try { cover = zip.read(at(attr(pic, 'href'))) } catch { /* without a cover */ } }
    const saga = named('calibre:series'), n = named('calibre:series_index')
    const language = all('language')[0]
    return {
      title: all('title')[0], authors: all('creator').map(displayAuthor), description: all('description')[0],
      language: language && /^[a-z]{2,3}(-|_|$)/i.test(language) ? language.slice(0, 2).toLowerCase() : language,
      year: /\b(1[4-9]|20)\d\d\b/.exec(all('date').join(' '))?.[0],
      series: saga ? attr(saga, 'content') + (n && Number(attr(n, 'content')) ? ` ${Number(attr(n, 'content'))}` : '') : undefined, cover,
    }
  } finally { zip.close() }
}

/** The reason a book cannot be opened; null when it can. */
export function faultOf(file: string, format: 'epub' | 'pdf'): string | null {
  try {
    if (format === 'epub') { lookInside(file); return null }
    const fd = openSync(file, 'r')
    try {
      const size = fstatSync(fd).size, n = Math.min(size, 4096), head = Buffer.alloc(Math.min(size, 1024)), tail = Buffer.alloc(n)
      readSync(fd, head, 0, head.length, 0); readSync(fd, tail, 0, n, size - n)
      if (!head.includes('%PDF')) return 'No es un PDF'
      return tail.includes('%%EOF') || tail.includes('startxref') ? null : 'El PDF está cortado'
    } finally { closeSync(fd) }
  } catch (e: any) { return e?.code ? 'El archivo no se puede leer' : e.message }
}
