import { createReadStream, statSync } from 'node:fs'
import { dirname, join } from 'node:path'
import type { FastifyInstance, FastifyRequest } from 'fastify'
import type Database from 'better-sqlite3'
import { PAGE_SIZE, type BookDetail, type BookSummary, type Category, type Home, type Page } from '../../../shared/api'
import type { Ctx } from '../app'
import { HttpError } from '../errors'
import { bookFile, first, HIDDEN, ownCover, pageOf } from '../library'
import { findCover } from '../scan'
import { thumbnail } from '../thumbs'

const SELECT = `select b.*, p.progress as p_progress, p.finished as p_finished, p.user_id as p_user, p.updated_at as p_at
  from books b left join progress p on p.book_id = b.id and p.user_id = ?`
const STARTED = '(p.user_id is not null and (p.progress > 0 or p.finished = 1))'

export function toSummary(r: any): BookSummary {
  const s: BookSummary = {
    id: r.id, title: r.title, authors: JSON.parse(r.authors), category: r.category,
    format: r.format, addedAt: r.added_at,
  }
  if (r.series) s.series = r.series
  if (r.cover_v) s.coverV = r.cover_v
  if (r.description) s.about = true
  if (r.p_user != null) {
    s.progress = r.p_progress
    s.finished = !!r.p_finished
    if (r.p_at) s.readAt = r.p_at
  }
  return s
}

function toDetail(r: any): BookDetail {
  const d: BookDetail = { ...toSummary(r), sizeBytes: r.size_bytes }
  if (r.description) d.description = r.description
  if (r.language) d.language = r.language
  if (r.year) d.year = r.year
  return d
}

/** Turns free text into a safe FTS5 prefix query; null when there is nothing to search. */
export function ftsQuery(q: string): string | null {
  const tokens = q.normalize('NFC').match(/[\p{L}\p{N}]+/gu)
  if (!tokens) return null
  return tokens.slice(0, 8).map(t => `"${t}"*`).join(' ')
}

export function summariesByIds(db: Database.Database, userId: number, ids: string[]): BookSummary[] {
  if (!ids.length) return []
  const rows = db.prepare(`${SELECT} where b.id in (${ids.map(() => '?').join(',')})`).all(userId, ...ids) as any[]
  const byId = new Map(rows.map(r => [r.id, toSummary(r)]))
  return ids.map(id => byId.get(id)).filter((b): b is BookSummary => !!b)
}

export default function catalogRoutes(app: FastifyInstance, { db, auth, booksDir, dataDir }: Ctx) {
  const pre = { preHandler: auth.requireUser }
  /** Whoever runs the library looks a book over before the others can see it. */
  const seen = (req: FastifyRequest) => (req.user.role === 'admin' ? `in (0, ${HIDDEN})` : '= 0')
  const visible = (req: FastifyRequest) => {
    const row = db.prepare(`select * from books where id = ? and missing ${seen(req)}`).get((req.params as { id: string }).id) as any
    if (!row) throw new HttpError(404, 'Ese libro no existe')
    return row
  }

  app.get('/categories', pre, async (): Promise<Category[]> =>
    db.prepare('select category as name, count(*) as count from books where missing = 0 group by category order by category').all() as Category[])

  app.get('/books', pre, async (req): Promise<Page<BookSummary>> => {
    const q = first(req.query), page = pageOf(q.page)
    const where = ['b.missing = 0']
    const args: unknown[] = []
    if (q.status === 'in-progress') where.push(`${STARTED} and p.finished = 0`)
    else if (q.status === 'finished') where.push('p.finished = 1')
    else if (q.status === 'not-started') where.push(`not ${STARTED}`)
    if (q.category) { where.push('b.category = ?'); args.push(q.category) }
    if (q.format === 'epub' || q.format === 'pdf') { where.push('b.format = ?'); args.push(q.format) }
    if (q.series) { where.push('b.series = ?'); args.push(q.series) }
    // They are kept as JSON: with its quotes, a name is found whole or not at all.
    if (q.author) { where.push('instr(b.authors, ?) > 0'); args.push(JSON.stringify(q.author)) }
    const match = q.q ? ftsQuery(q.q) : null
    if (match) { where.push('b.rowid in (select rowid from books_fts where books_fts match ?)'); args.push(match) } else if (q.q?.trim()) where.push('0') // only signs: no book is called that, instead of all of them
    const order = q.sort === 'author' ? 'b.sort_author, b.sort_title'
      : q.sort === 'added' ? 'b.added_at desc, b.sort_title'
      : 'b.sort_title, b.title'
    const mine = 'left join progress p on p.book_id = b.id and p.user_id = ?', cond = where.join(' and '), from = `from books b ${mine} where ${cond}`
    // What this person has read only counts when it is asked about.
    const total = (/\bp\./.test(cond) ? db.prepare(`select count(*) ${from}`).pluck().get(req.user.id, ...args) : db.prepare(`select count(*) from books b where ${cond}`).pluck().get(...args)) as number
    const rows = db.prepare(`select b.*, p.progress as p_progress, p.finished as p_finished, p.user_id as p_user, p.updated_at as p_at ${from} order by ${order}, b.id limit ? offset ?`)
      .all(req.user.id, ...args, PAGE_SIZE, page * PAGE_SIZE)
    return { items: rows.map(toSummary), total, page, can: ['fold', 'format'] }
  })

  app.get('/home', pre, async (req): Promise<Home> => ({
    continueReading: (db.prepare(`${SELECT} where b.missing = 0 and ${STARTED} and p.finished = 0 order by p.updated_at desc limit 10`).all(req.user.id) as any[]).map(toSummary),
    recentlyAdded: (db.prepare(`${SELECT} where b.missing = 0 order by b.added_at desc, b.sort_title, b.id limit 20`).all(req.user.id) as any[]).map(toSummary),
  }))

  app.get('/books/:id', pre, async (req): Promise<BookDetail> => {
    const { id } = req.params as { id: string }
    const row = db.prepare(`${SELECT} where b.id = ? and b.missing ${seen(req)}`).get(req.user.id, id) as any
    if (!row) throw new HttpError(404, 'Ese libro no existe')
    // What a catalogue said, until whoever runs the library takes it or turns it down.
    row.description ||= db.prepare("select description from finds where book_id = ? and state = 'found'").pluck().get(id)
    return toDetail(row)
  })

  /** The cover in the library's folder, also when the book has been given another file. */
  const beside = (row: any) => {
    const path = row.path.startsWith('@') ? db.prepare("select json_extract(original, '$.path') from edits where book_id = ?").pluck().get(row.id) as string | undefined : row.path
    return path && !path.startsWith('@') ? findCover(dirname(join(booksDir, path))) : null
  }
  app.get('/books/:id/cover', pre, async (req, reply) => {
    const row = visible(req)
    const width = (req.query as { w?: string }).w === '480' ? 480 : 240
    const buf = await thumbnail(dataDir, row.id, row.cover_v, width, () => ownCover(dataDir, row.id) ?? (row.has_cover ? beside(row) : null))
    if (!buf) throw new HttpError(404, 'Sin portada')
    return reply.header('content-type', 'image/jpeg').header('cache-control', 'private, max-age=604800').send(buf)
  })

  app.get('/books/:id/file', pre, async (req, reply) => {
    const row = visible(req)
    const file = bookFile(booksDir, dataDir, row.path)
    let size: number, tag: string
    try { const s = statSync(file); size = s.size; tag = `"${size.toString(36)}-${Math.round(s.mtimeMs).toString(36)}-${s.ino.toString(36)}"` } catch { throw new HttpError(404, 'El archivo de este libro no está disponible') }
    reply.header('content-type', row.format === 'epub' ? 'application/epub+zip' : 'application/pdf')
      .header('accept-ranges', 'bytes').header('cache-control', 'private, no-store').header('etag', tag)
    if ((req.headers['if-none-match'] ?? '').split(',').some(t => t.trim() === tag)) return reply.status(304).send()
    // The rest of a file is of use only to whoever has the beginning of that very one.
    const same = !req.headers['if-range'] || req.headers['if-range'] === tag
    const m = same ? /^bytes=(\d*)-(\d*)$/.exec(req.headers.range ?? '') : null
    if (m && (m[1] || m[2])) {
      let start = m[1] ? Number(m[1]) : Math.max(0, size - Number(m[2]))
      let end = m[1] && m[2] ? Math.min(Number(m[2]), size - 1) : size - 1
      if (start > end || start >= size) return reply.status(416).header('content-range', `bytes */${size}`).send()
      return reply.status(206).header('content-range', `bytes ${start}-${end}/${size}`).header('content-length', end - start + 1)
        .send(createReadStream(file, { start, end }))
    }
    return reply.header('content-length', size).send(createReadStream(file))
  })
}
