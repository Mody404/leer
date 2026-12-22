import { createHash } from 'node:crypto'
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs'
import { extname, join } from 'node:path'
import type Database from 'better-sqlite3'
import type { ScanResult } from '../../shared/api'

const COVER = /^cover\.(jpe?g|png|webp)$/i

interface Found {
  id: string; path: string; category: string; title: string; authors: string; author_sort: string
  series: string | null; description: string | null; language: string | null; year: string | null
  format: 'epub' | 'pdf'; size_bytes: number; has_cover: number; added_at: number
}
const FIELDS = ['path', 'category', 'title', 'authors', 'author_sort', 'series', 'description', 'language', 'year', 'format', 'size_bytes', 'has_cover', 'added_at'] as const

const str = (v: unknown): string | null => (typeof v === 'string' && v.trim() ? v.trim() : null)

/** "Apellido, Nombre" → "Nombre Apellido" */
export function displayAuthor(raw: string): string {
  const parts = raw.split(',').map(s => s.trim())
  return parts.length === 2 && parts[0] && parts[1] ? `${parts[1]} ${parts[0]}` : raw.trim()
}

function readMeta(folder: string): Record<string, unknown> {
  try {
    const m = JSON.parse(readFileSync(join(folder, 'metadata.json'), 'utf8'))
    return m && typeof m === 'object' && !Array.isArray(m) ? m : {}
  } catch {
    return {}
  }
}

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
    const format = ext === '.epub' ? 'epub' : 'pdf'
    const better = !best || (format === 'epub' && best.format === 'pdf') || (format === best.format && st.size > best.size)
    if (better) best = { name, format, size: st.size, mtime: Math.round(st.mtimeMs) }
  }
  if (!best) return null
  const meta = readMeta(folder)
  const rawAuthors = Array.isArray(meta.authors) ? meta.authors.map(str).filter((a): a is string => !!a) : []
  const firstSeries = Array.isArray(meta.series) ? meta.series[0] : undefined
  const series = str(firstSeries) ?? (firstSeries && typeof firstSeries === 'object' ? str((firstSeries as any).name) : null)
  const rel = `${category}/${folderName}`
  return {
    id: createHash('sha1').update(rel).digest('hex').slice(0, 16),
    path: join(category, folderName, best.name),
    category,
    title: str(meta.title) ?? folderName,
    authors: JSON.stringify(rawAuthors.map(displayAuthor)),
    author_sort: rawAuthors.join(' & '),
    series,
    description: str(meta.description),
    language: str(meta.language),
    year: str(meta.publishedYear) ?? (typeof meta.publishedYear === 'number' ? String(meta.publishedYear) : null),
    format: best.format,
    size_bytes: best.size,
    has_cover: names.some(n => COVER.test(n)) ? 1 : 0,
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

export function scanLibrary(db: Database.Database, booksDir: string): ScanResult {
  const result: ScanResult = { added: 0, updated: 0, missing: 0 }
  // An unmounted or absent library must not flag every book as gone.
  if (!existsSync(booksDir)) return result

  const found: Found[] = []
  for (const category of dirs(booksDir)) {
    for (const folder of dirs(join(booksDir, category))) {
      const b = readBook(booksDir, category, folder)
      if (b) found.push(b)
    }
  }

  const insert = db.prepare(`insert into books(id, ${FIELDS.join(', ')}, missing) values (@id, ${FIELDS.map(f => '@' + f).join(', ')}, 0)`)
  const update = db.prepare(`update books set ${FIELDS.map(f => `${f} = @${f}`).join(', ')}, missing = 0 where id = @id`)
  const rowidOf = db.prepare('select rowid from books where id = ?').pluck()
  const ftsDelete = db.prepare('delete from books_fts where rowid = ?')
  const ftsInsert = db.prepare('insert into books_fts(rowid, title, authors, series) values (?,?,?,?)')
  const index = (b: Found) => {
    const rowid = rowidOf.get(b.id)
    ftsDelete.run(rowid)
    ftsInsert.run(rowid, b.title, (JSON.parse(b.authors) as string[]).join(' '), b.series ?? '')
  }

  db.transaction(() => {
    const existing = new Map((db.prepare('select * from books').all() as any[]).map(r => [r.id, r]))
    const seen = new Set<string>()
    for (const b of found) {
      if (seen.has(b.id)) continue
      seen.add(b.id)
      const old = existing.get(b.id)
      if (!old) {
        insert.run(b)
        index(b)
        result.added++
      } else if (old.missing || FIELDS.some(f => old[f] !== b[f])) {
        update.run(b)
        index(b)
        result.updated++
      }
    }
    const markMissing = db.prepare('update books set missing = 1 where id = ?')
    for (const [id, old] of existing) {
      if (!seen.has(id) && !old.missing) {
        markMissing.run(id)
        result.missing++
      }
    }
  })()
  return result
}
