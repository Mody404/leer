import { createHash } from 'node:crypto'
import { closeSync, existsSync, openSync, readdirSync, readFileSync, readSync, statSync } from 'node:fs'
import { extname, join } from 'node:path'
import type Database from 'better-sqlite3'
import type { ScanResult } from '../../shared/api'
import { bookFile, corrected, HIDDEN, SENT } from './library'
import { sortKeys } from './order'
import { cleanText, describeBook, displayAuthor } from './describe'
import { forgetThumbs, thumbMade } from './thumbs'

export { displayAuthor }

const COVER = /^cover\.(jpe?g|png|webp)$/i

interface Found {
  id: string; path: string; category: string; title: string; authors: string; author_sort: string
  series: string | null; description: string | null; language: string | null; year: string | null
  format: 'epub' | 'pdf'; size_bytes: number; has_cover: number; added_at: number
  search_title: string // not a column: only for the search index
  cover_at: number // nor this: when its cover was put there
}
const FIELDS = ['path', 'category', 'title', 'authors', 'author_sort', 'series', 'description', 'language', 'year', 'format', 'size_bytes', 'has_cover', 'added_at'] as const
const WRITTEN = [...FIELDS, 'sort_title', 'sort_author'] as const

const str = (v: unknown): string | null => (typeof v === 'string' && v.trim() ? v.trim() : null)

const INDEX_VERSION = '2' // bump when what goes into the search index changes

/** What a file really is: some arrive with the wrong extension, and the reader must know. */
function sniff(file: string, byName: 'epub' | 'pdf'): 'epub' | 'pdf' {
  let fd: number | undefined
  try {
    fd = openSync(file, 'r')
    const head = Buffer.alloc(5)
    readSync(fd, head, 0, 5, 0)
    if (head.subarray(0, 4).toString('latin1') === '%PDF') return 'pdf'
    if (head[0] === 0x50 && head[1] === 0x4b && head[2] === 3 && head[3] === 4) return 'epub'
  } catch { /* unreadable: go by the name */ } finally {
    if (fd !== undefined) closeSync(fd)
  }
  return byName
}

function readMeta(folder: string): Record<string, unknown> {
  try {
    const m = JSON.parse(readFileSync(join(folder, 'metadata.json'), 'utf8'))
    return m && typeof m === 'object' && !Array.isArray(m) ? m : {}
  } catch {
    return {}
  }
}

/** Also when it was put there with an old date. */
const changedAt = (file: string) => { try { const s = statSync(file); return Math.max(s.mtimeMs, s.ctimeMs) } catch { return 0 } }

function dirs(path: string): string[] {
  try {
    return readdirSync(path, { withFileTypes: true }).filter(d => d.isDirectory()).map(d => d.name)
  } catch {
    return []
  }
}

function readBook(booksDir: string, category: string, folderName: string): Found | null {
  const folder = join(booksDir, category, folderName)
  let names: string[]
  try { names = readdirSync(folder) } catch { return null }
  let best: { name: string; format: 'epub' | 'pdf'; size: number; mtime: number } | null = null
  for (const name of names) {
    const ext = extname(name).toLowerCase()
    if (ext !== '.epub' && ext !== '.pdf') continue
    let st
    try { st = statSync(join(folder, name)) } catch { continue }
    if (!st.isFile() || st.size === 0) continue
    const format = sniff(join(folder, name), ext === '.epub' ? 'epub' : 'pdf')
    const better = !best || (format === 'epub' && best.format === 'pdf') || (format === best.format && st.size > best.size)
    if (better) best = { name, format, size: st.size, mtime: Math.round(st.mtimeMs) }
  }
  if (!best) return null
  const meta = readMeta(folder)
  const rawAuthors = Array.isArray(meta.authors) ? meta.authors.map(str).filter((a): a is string => !!a) : []
  const named = describeBook(folderName, meta)
  const rel = `${category}/${folderName}`, cover = names.find(n => COVER.test(n))
  return {
    id: createHash('sha1').update(rel).digest('hex').slice(0, 16),
    path: join(category, folderName, best.name),
    category,
    title: named.title,
    authors: JSON.stringify(named.authors),
    author_sort: rawAuthors.map(cleanText).join(' & ') || named.authors.join(' & '),
    series: named.series,
    search_title: named.searchTitle,
    description: str(meta.description),
    language: str(meta.language),
    year: str(meta.publishedYear) ?? (typeof meta.publishedYear === 'number' ? String(meta.publishedYear) : null),
    format: best.format,
    size_bytes: best.size,
    has_cover: cover ? 1 : 0,
    cover_at: cover ? changedAt(join(folder, cover)) : 0,
    added_at: best.mtime,
  }
}

export function findCover(folder: string): string | null {
  try {
    const name = readdirSync(folder).find(n => COVER.test(n))
    return name ? join(folder, name) : null
  } catch {
    return null
  }
}

/** The books in the folders, stopping after each one. */
function* look(booksDir: string): Generator<void, Found[] | null> {
  // An unmounted or absent library must not flag every book as gone. Unmounted, it is an empty folder.
  const categories = existsSync(booksDir) ? dirs(booksDir) : []
  if (!categories.length) return null
  const found: Found[] = []
  for (const category of categories) {
    for (const folder of dirs(join(booksDir, category))) {
      const b = readBook(booksDir, category, folder)
      if (b) found.push(b)
      yield
    }
  }
  return found
}

export function scanLibrary(db: Database.Database, booksDir: string, dataDir?: string): ScanResult {
  const steps = look(booksDir)
  for (;;) { const s = steps.next(); if (s.done) return settle(db, booksDir, dataDir, s.value) }
}

const going = new WeakMap<Database.Database, Promise<ScanResult>>()
/** The same without holding up everyone else, which with thousands of books would be a while. One at a time. */
export function scanSoon(db: Database.Database, booksDir: string, dataDir?: string): Promise<ScanResult> {
  const now = going.get(db)
  if (now) return now
  const work = (async () => {
    const steps = look(booksDir)
    for (let n = 1; ; n++) {
      const s = steps.next()
      if (s.done) return settle(db, booksDir, dataDir, s.value)
      if (n % 5 === 0) await new Promise(r => setImmediate(r))
    }
  })().finally(() => going.delete(db))
  going.set(db, work)
  return work
}

function settle(db: Database.Database, booksDir: string, dataDir: string | undefined, found: Found[] | null): ScanResult {
  const result: ScanResult = { added: 0, updated: 0, missing: 0 }
  if (!found) return result

  // What whoever runs the library has corrected by hand stays, whatever the folders say.
  const edits = new Map((db.prepare('select * from edits').all() as any[]).map(e => [e.book_id as string, e]))
  const keepOriginal = db.prepare('update edits set original = ? where book_id = ?')
  const originals: [string, string][] = []
  const hidden = new Set<string>()
  // What their epubs say, when the folder says nothing.
  const inside = new Map((db.prepare('select * from inside where description is not null').all() as any[]).map(i => [i.book_id as string, i]))
  const own = (b: Found) => { const i = inside.get(b.id); if (!b.description && i && i.path === b.path && i.size === b.size_bytes) b.description = i.description }
  for (const b of found) {
    own(b)
    const e = edits.get(b.id)
    if (!e) continue
    if (e.hidden) hidden.add(b.id)
    originals.push([JSON.stringify(b), b.id])
    Object.assign(b, corrected(b, JSON.parse(e.fields)))
    if (e.file && dataDir) {
      try {
        const st = statSync(bookFile(booksDir, dataDir, e.file))
        Object.assign(b, { path: e.file, format: extname(e.file) === '.pdf' ? 'pdf' : 'epub', size_bytes: st.size })
      } catch { /* the new file is gone: the one of the library will do */ }
      if (!('description' in JSON.parse(e.fields))) own(b)
    }
  }

  const row = ({ search_title: _s, cover_at: _c, ...columns }: Found) => ({ ...columns, ...sortKeys(columns) })
  const insert = db.prepare(`insert into books(id, ${WRITTEN.join(', ')}, missing) values (@id, ${WRITTEN.map(f => '@' + f).join(', ')}, 0)`)
  const update = db.prepare(`update books set ${WRITTEN.map(f => `${f} = @${f}`).join(', ')}, missing = 0 where id = @id`)
  const rowidOf = db.prepare('select rowid from books where id = ?').pluck()
  const ftsDelete = db.prepare('delete from books_fts where rowid = ?')
  const ftsInsert = db.prepare('insert into books_fts(rowid, title, authors, series) values (?,?,?,?)')
  const index = (b: Found) => {
    const rowid = rowidOf.get(b.id)
    ftsDelete.run(rowid)
    ftsInsert.run(rowid, b.search_title, (JSON.parse(b.authors) as string[]).join(' '), b.series ?? '')
  }

  db.transaction(() => {
    for (const o of originals) keepOriginal.run(...o)
    const existing = new Map((db.prepare('select * from books').all() as any[]).map(r => [r.id, r]))
    const seen = new Set<string>(), sound = db.prepare('delete from faults where book_id = ?')
    const hide = db.prepare(`update books set missing = ${HIDDEN} where id = ?`)
    const reindexAll = db.prepare("select value from meta where key = 'index_version'").pluck().get() !== INDEX_VERSION
    for (const b of found) {
      if (seen.has(b.id)) continue
      seen.add(b.id)
      const old = existing.get(b.id)
      // What was said of the file there was does not go for another.
      if (old && (old.missing === 1 || old.path !== b.path || old.size_bytes !== b.size_bytes || old.added_at !== b.added_at)) sound.run(b.id)
      if (!old) {
        insert.run(row(b))
        index(b)
        result.added++
      } else if (hidden.has(b.id)) {
        if (old.missing !== HIDDEN || FIELDS.some(f => old[f] !== b[f])) { update.run(row(b)); index(b); hide.run(b.id) }
      } else if (old.missing || FIELDS.some(f => old[f] !== b[f])) {
        update.run(row(b))
        index(b)
        result.updated++
      } else if (reindexAll) index(b)
    }
    db.prepare("insert into meta(key, value) values ('index_version', ?) on conflict(key) do update set value = excluded.value").run(INDEX_VERSION)
    const markMissing = db.prepare('update books set missing = 1 where id = ?')
    for (const [id, old] of existing) {
      // Those sent from the app are not among the library's folders.
      if (old.path.startsWith(SENT)) continue
      // Its folder went, but it was given a file of its own.
      if (!seen.has(id) && old.path.startsWith('@') && dataDir && existsSync(bookFile(booksDir, dataDir, old.path))) continue
      if (!seen.has(id) && !old.missing) {
        markMissing.run(id)
        result.missing++
      }
    }
  })()
  if (dataDir) freshCovers(db, dataDir, found)
  return result
}
/** A cover changed in its folder is seen, here and in the apps, instead of the small one made from the one before. */
function freshCovers(db: Database.Database, dataDir: string, found: Found[]) {
  const kept = new Map(found.map(b => [b.id, b.cover_at])), again = db.prepare('update books set cover_v = cover_v + 1 where id = ? and cover_v = ?')
  for (const b of db.prepare('select id, cover_v from books where own_cover = 0').all() as { id: string; cover_v: number }[]) {
    const at = kept.get(b.id), made = at === undefined ? 0 : thumbMade(dataDir, b.id, b.cover_v)
    if (made && (!at || at > made) && again.run(b.id, b.cover_v).changes) forgetThumbs(dataDir, b.id, b.cover_v + 1)
  }
}
