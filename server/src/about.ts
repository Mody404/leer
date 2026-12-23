import { posix } from 'node:path'
import type Database from 'better-sqlite3'
import { bookFile } from './library'
import { fold } from './titles'
import { Zip } from './zip'

// Most epubs carry their own summary: in their index, or on a page called "Sinopsis". Nobody has to be asked for those.

const INDEX_MOST = 8 * 1_048_576, PAGE_MOST = 262_144
/** Less than this is a word or two; more, a chapter that is called like that. */
const LEAST = 60, MOST = 6000
const NAMES: Record<string, string> = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ', iquest: '¿', iexcl: '¡', laquo: '«', raquo: '»', mdash: '—', ndash: '–', hellip: '…', ldquo: '“', rdquo: '”', lsquo: '‘', rsquo: '’', ntilde: 'ñ', Ntilde: 'Ñ', uuml: 'ü', ccedil: 'ç', aacute: 'á', eacute: 'é', iacute: 'í', oacute: 'ó', uacute: 'ú', Aacute: 'Á', Eacute: 'É', Iacute: 'Í', Oacute: 'Ó', Uacute: 'Ú' }
const decode = (s: string) => s.replace(/&(#x[0-9a-f]+|#\d+|\w+);/gi, (all, c: string) => {
  if (c[0] !== '#') return NAMES[c] ?? all
  const n = /^#x/i.test(c) ? parseInt(c.slice(2), 16) : parseInt(c.slice(1), 10)
  return n > 0 && n < 0x110000 ? String.fromCodePoint(n) : ' '
})
/** The text of a bit of a page, a line for each paragraph. */
const lines = (html: string) => decode(html.replace(/\s+/g, ' ').replace(/<br\s*\/?>|<\/(p|div|li|h\d|tr|blockquote)>/gi, '\n').replace(/<[^>]+>/g, '')).split('\n').map(l => l.replace(/\s+/g, ' ').trim()).filter(Boolean)
const TITLE = /^(sinopsis|synopsis|argumento|contraportada|contracubierta|resumen|descripcion)$/
const NAMED = /sinopsis|synopsis|argumento|contraportada|contracubierta/i
const attr = (tag: string, name: string) => decode(new RegExp(`\\s${name}\\s*=\\s*["']([^"']*)["']`, 'i').exec(tag)?.[1] ?? '')
const good = (l: string[]) => { const t = l.filter(x => !TITLE.test(fold(x))).join('\n'); return t.length >= LEAST && t.length <= MOST ? t : null }

export function aboutIn(file: string): string | null {
  let zip: Zip
  try { zip = new Zip(file) } catch { return null }
  try {
    const path = attr(/<rootfile\s[^>]*>/i.exec(zip.read('META-INF/container.xml', INDEX_MOST).toString('utf8'))?.[0] ?? '', 'full-path')
    const opf = zip.read(path, INDEX_MOST).toString('utf8'), base = posix.dirname(path)
    for (const m of opf.matchAll(/<(?:dc:)?description(?:\s[^>]*)?>([\s\S]*?)<\/(?:dc:)?description>/gi)) {
      const raw = m[1].replace(/<!\[CDATA\[|\]\]>/g, ''), t = good(lines(/&lt;\/?[a-z]/i.test(raw) ? decode(raw) : raw))
      if (t) return t
    }
    const at = (href: string) => { try { return posix.normalize(posix.join(base, decodeURIComponent(href.split('#')[0]))) } catch { return href } }
    const items = [...opf.matchAll(/<(?:opf:)?item\s[^>]*>/gi)].map(m => m[0]).filter(i => /html/i.test(attr(i, 'media-type'))), byId = new Map(items.map(i => [attr(i, 'id'), at(attr(i, 'href'))]))
    const spine = [...opf.matchAll(/<(?:opf:)?itemref\s[^>]*>/gi)].map(m => byId.get(attr(m[0], 'idref'))).filter((p): p is string => !!p)
    const named = items.filter(i => NAMED.test(posix.basename(attr(i, 'href')))).map(i => at(attr(i, 'href')))
    // It comes before the first chapter, or closes the book.
    for (const p of new Set([...named, ...spine.slice(0, 6), ...spine.slice(-2)])) {
      let body: string
      try { body = zip.read(p, PAGE_MOST).toString('utf8') } catch { continue }
      const l = lines(body.replace(/^[\s\S]*?<body[^>]*>/i, '').replace(/<(style|script)[\s\S]*?<\/\1>/gi, ''))
      if (!named.includes(p) && !l.slice(0, 3).some(x => TITLE.test(fold(x)))) continue
      const t = good(l)
      // A page of short lines is the list of chapters, with this among them.
      if (t && t.length / l.length >= 40) return t
    }
    return null
  } catch { return null } finally { zip.close() }
}

const EMPTY = "coalesce(b.description, '') = ''"
/** Nobody has emptied it on purpose. */
const FREE = "not exists (select 1 from edits e where e.book_id = b.id and json_type(e.fields, '$.description') is not null)"
const going = new WeakMap<Database.Database, Promise<number>>()
/** Opens, once each, the epubs of the books without a summary. Says how many have one now. */
export function readAbouts(db: Database.Database, booksDir: string, dataDir: string): Promise<number> {
  const now = going.get(db)
  if (now) return now
  const work = (async () => {
    const all = db.prepare(`select b.id, b.path, b.size_bytes from books b left join inside i on i.book_id = b.id and i.path = b.path and i.size = b.size_bytes
      where b.missing <> 1 and b.format = 'epub' and ${EMPTY} and i.book_id is null`).all() as { id: string; path: string; size_bytes: number }[]
    const keep = db.prepare('insert into inside(book_id, path, size, description) values (@id, @path, @size_bytes, @description) on conflict(book_id) do update set path = excluded.path, size = excluded.size, description = excluded.description')
    const fill = db.prepare(`update books as b set description = @description where b.id = @id and ${EMPTY} and ${FREE}`)
    let filled = 0
    for (const b of all) {
      if (!db.open) return filled
      const row = { ...b, description: aboutIn(bookFile(booksDir, dataDir, b.path)) }
      db.transaction(() => { keep.run(row); if (row.description) filled += fill.run({ id: b.id, description: row.description }).changes })()
      // Everyone else goes first.
      await new Promise(r => setTimeout(r, 3))
    }
    return filled
  })().finally(() => going.delete(db))
  going.set(db, work)
  return work
}
