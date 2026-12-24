import { randomBytes } from 'node:crypto'
import { createWriteStream, existsSync, mkdirSync, renameSync, rmSync, statSync } from 'node:fs'
import { statfs } from 'node:fs/promises'
import { basename, extname, join } from 'node:path'
import { Transform } from 'node:stream'
import { pipeline } from 'node:stream/promises'
import type { FastifyInstance, FastifyRequest } from 'fastify'
import sharp from 'sharp'
import { z } from 'zod'
import type { ManagedBook, Overview, Report, Review } from '../../../shared/api'
import type { Ctx } from '../app'
import { backup, backups } from '../db'
import { describeBook } from '../describe'
import { HttpError, ValidationError } from '../errors'
import { bookFile, corrected, faultOf, first, HIDDEN, lookInside, note, pageOf, ownCover, REPLACED, SENT, type Fields, type Inside } from '../library'
import { sortKeys } from '../order'
import { forgetThumbs } from '../thumbs'
import { ftsQuery, summariesByIds, toSummary } from './catalog'

const optional = (n: number) => z.string().trim().max(n).nullable().optional()
const Edit = z.object({
  title: z.string().trim().min(1).max(400).optional(),
  authors: z.array(z.string().trim().min(1).max(200)).max(20).optional(),
  category: z.string().trim().min(1).max(100).optional(),
  series: optional(200), description: optional(20_000), language: optional(20), year: optional(10),
  hidden: z.boolean().optional(),
})
const Batch = Edit.omit({ title: true, description: true }).extend({ ids: z.array(z.string().max(64)).min(1).max(500) }).strict().refine(b => Object.keys(b).length > 1)
const ReviewBody = z.object({ stars: z.number().int().min(0).max(5), text: z.string().trim().max(5000) }).refine(b => b.stars > 0 || b.text)
const ReportBody = z.object({ id: z.string().min(1).max(64), bookId: z.string().min(1).max(64), kind: z.enum(['broken', 'wrong', 'details', 'cover', 'other']), note: z.string().trim().max(1000).optional() })
const Answer = z.object({ status: z.enum(['pending', 'done', 'refused']), reply: z.string().max(500).optional() })
/** Where the books sent go until someone says otherwise. */
const UNSORTED = 'Subidos', MOST_BATCHES = 30
const MANAGED_PAGE = 50, MOST_REPORTS = 50
export const MOST_BYTES = 600 * 1_048_576
const LEAVE_FREE = 1_073_741_824

/** What looking after the books shares with the rest of the care they get. */
export interface LibraryTools {
  log: (req: FastifyRequest, action: string, detail: string) => void
  correct: (r: any, fields: z.infer<typeof Edit>) => string
  managedById: (id: string) => ManagedBook
  setCover: (id: string, picture: Buffer) => Promise<number>
  /** Keeps how the books were before a change in several. Gives the number to take it back with. */
  remember: (fields: string[], before: unknown[]) => number
}

export default function libraryRoutes(app: FastifyInstance, { db, auth, booksDir, dataDir }: Ctx): LibraryTools {
  const pre = { preHandler: auth.requireUser }, admin = { preHandler: auth.requireAdmin }
  // Files come as they are and go straight to the disk, whatever they measure.
  app.addContentTypeParser('application/octet-stream', (_req, payload, done) => done(null, payload))

  const log = (req: FastifyRequest, action: string, detail: string) => note(db, req.user.id, action, detail)
  // What was on its way when the server stopped is of no use to anyone.
  rmSync(join(dataDir, 'llegando'), { recursive: true, force: true })
  const row = (id: string, all = false) => {
    const r = db.prepare(`select * from books where id = ?${all ? '' : ' and missing = 0'}`).get(id) as any
    if (!r) throw new HttpError(404, 'Ese libro no existe')
    return r
  }

  // ---- What each person says about the books, for the others to read.

  const review = (r: any, me: number): Review => ({ userId: r.user_id, username: r.username, stars: r.stars, text: r.text, updatedAt: r.updated_at, mine: r.user_id === me, ...(r.removed ? { removed: true } : {}) })
  const REVIEWS = 'select r.*, u.username from reviews r join users u on u.id = r.user_id'
  app.get('/books/:id/reviews', pre, async (req): Promise<Review[]> =>
    // One taken down is still seen by whoever wrote it, who is told.
    (db.prepare(`${REVIEWS} where r.book_id = ? and (r.removed = 0 or r.user_id = ?) order by r.user_id = ? desc, r.updated_at desc limit 200`).all((req.params as any).id, req.user.id, req.user.id) as any[]).map(r => review(r, req.user.id)))
  app.put('/books/:id/review', pre, async req => {
    const id = (req.params as any).id, body = ReviewBody.parse(req.body), now = Date.now()
    row(id)
    db.prepare(`insert into reviews(user_id, book_id, stars, text, created_at, updated_at) values (?,?,?,?,?,?)
      on conflict(user_id, book_id) do update set stars = excluded.stars, text = excluded.text, updated_at = excluded.updated_at`).run(req.user.id, id, body.stars, body.text, now, now)
    return { ok: true }
  })
  app.delete('/books/:id/review', pre, async req => {
    db.prepare('delete from reviews where user_id = ? and book_id = ? and removed = 0').run(req.user.id, (req.params as any).id)
    return { ok: true }
  })
  app.get('/admin/reviews', admin, async (req): Promise<Review[]> => {
    const rows = db.prepare(`${REVIEWS} order by r.updated_at desc limit 300`).all() as any[]
    const books = new Map(summariesByIds(db, req.user.id, [...new Set(rows.map(r => r.book_id as string))]).map(b => [b.id, b]))
    return rows.map(r => ({ ...review(r, req.user.id), ...(books.has(r.book_id) ? { book: books.get(r.book_id) } : {}) }))
  })
  app.patch('/admin/reviews/:user/:book', admin, async req => {
    const p = req.params as any, { removed } = z.object({ removed: z.boolean() }).parse(req.body)
    if (!db.prepare('update reviews set removed = ? where user_id = ? and book_id = ?').run(removed ? 1 : 0, Number(p.user), p.book).changes) throw new HttpError(404, 'Esa reseña no existe')
    log(req, removed ? 'Retirar reseña' : 'Devolver reseña', db.prepare('select title from books where id = ?').pluck().get(p.book) as string ?? p.book)
    return { ok: true }
  })

  // ---- Books that are broken, or are not the one they say.

  const REPORTS = 'select r.*, u.username from reports r join users u on u.id = r.user_id'
  const reports = (rows: any[], me: number, named: boolean): Report[] => {
    const books = new Map(summariesByIds(db, me, [...new Set(rows.map(r => r.book_id as string))]).map(b => [b.id, b]))
    return rows.map(r => ({ id: r.id, kind: r.kind, status: r.status, createdAt: r.created_at, ...(r.note ? { note: r.note } : {}), ...(r.reply ? { reply: r.reply } : {}),
      ...(books.has(r.book_id) ? { book: books.get(r.book_id) } : {}), ...(named ? { username: r.username } : {}) }))
  }
  app.get('/reports', pre, async req => reports(db.prepare(`${REPORTS} where r.user_id = ? order by r.created_at desc limit 100`).all(req.user.id) as any[], req.user.id, false))
  app.put('/reports/:id', pre, async req => {
    const body = ReportBody.parse(req.body)
    if (body.id !== (req.params as any).id) throw new ValidationError('Datos no válidos')
    row(body.bookId)
    const old = db.prepare('select user_id from reports where id = ?').pluck().get(body.id)
    if (old !== undefined) { if (old !== req.user.id) throw new HttpError(404, 'Ese aviso no existe'); return { ok: true } }
    if ((db.prepare("select count(*) from reports where user_id = ? and status = 'pending'").pluck().get(req.user.id) as number) >= MOST_REPORTS) throw new ValidationError('Ya tienes muchos avisos pendientes')
    const now = Date.now()
    db.prepare("insert into reports(id, user_id, book_id, kind, note, status, created_at, updated_at) values (?,?,?,?,?,'pending',?,?)").run(body.id, req.user.id, body.bookId, body.kind, body.note || null, now, now)
    return { ok: true }
  })
  app.get('/admin/reports', admin, async req => reports(db.prepare(`${REPORTS} order by r.status = 'pending' desc, r.created_at desc limit 500`).all() as any[], req.user.id, true))
  app.patch('/admin/reports/:id', admin, async req => {
    const body = Answer.parse(req.body)
    if (!db.prepare('update reports set status = ?, reply = ?, updated_at = ? where id = ?').run(body.status, body.reply || null, Date.now(), (req.params as any).id).changes) throw new HttpError(404, 'Ese aviso no existe')
    log(req, 'Contestar aviso', db.prepare('select b.title from reports r join books b on b.id = r.book_id where r.id = ?').pluck().get((req.params as any).id) as string ?? '')
    return { ok: true }
  })

  // ---- Looking after the books.

  const MANAGED = `select b.*, e.fields as e_fields, e.file as e_file, f.reason as f_reason,
    (select count(*) from reports r where r.book_id = b.id and r.status = 'pending') as n_reports,
    (select count(*) from progress p where p.book_id = b.id and (p.progress > 0 or p.finished = 1)) as n_readers
    from books b left join edits e on e.book_id = b.id left join faults f on f.book_id = b.id`
  /** One put in place of the library's, which can come back. Those sent have no other. */
  const newCover = (r: any) => !!r.own_cover && !r.path.startsWith(SENT)
  const managed = (r: any): ManagedBook => ({
    ...toSummary(r), sizeBytes: r.size_bytes, ...(r.description ? { description: r.description } : {}), ...(r.language ? { language: r.language } : {}), ...(r.year ? { year: r.year } : {}),
    state: r.missing === 0 ? 'visible' : r.missing === HIDDEN ? 'hidden' : 'missing', edited: (!!r.e_fields && r.e_fields !== '{}') || newCover(r), sent: r.path.startsWith(SENT), newFile: !!r.e_file,
    hasCover: !!r.has_cover || !!r.own_cover, path: r.path.startsWith('@') ? basename(r.path) : r.path, reports: r.n_reports, readers: r.n_readers, ...(r.f_reason ? { fault: r.f_reason } : {}),
  })
  const one = (id: string) => managed(db.prepare(`${MANAGED} where b.id = ?`).get(id) ?? row(id, true))
  const FILTERS: Record<string, string> = {
    all: 'b.missing <> 1', hidden: `b.missing = ${HIDDEN}`, missing: 'b.missing = 1', edited: `(e.fields <> '{}' or (b.own_cover = 1 and b.path not like '${SENT}%'))`, sent: `b.path like '${SENT}%'`,
    faults: 'f.book_id is not null and b.missing <> 1', nocover: 'b.has_cover = 0 and b.own_cover = 0 and b.missing = 0', noauthor: "b.authors = '[]' and b.missing = 0",
    noabout: "coalesce(b.description, '') = '' and b.missing = 0", noyear: "coalesce(b.year, '') = '' and b.missing = 0", nocategory: `b.category in ('', '${UNSORTED}') and b.missing = 0`,
    unread: 'b.missing = 0 and not exists (select 1 from progress p where p.book_id = b.id and (p.progress > 0 or p.finished = 1))',
    repeated: "b.missing = 0 and exists (select 1 from books o where o.missing = 0 and o.id <> b.id and o.sort_title = b.sort_title and o.sort_author = b.sort_author) and not exists (select 1 from apart x where x.sort_title = b.sort_title and x.sort_author = b.sort_author)",
  }
  const TITLE = 'b.sort_title, b.title, b.id'
  const ORDERS: Record<string, string> = { title: TITLE, added: 'b.added_at desc, b.id', size: 'b.size_bytes desc, b.id', readers: `coalesce(n.n, 0) desc, ${TITLE}` }
  app.get('/admin/books', admin, async req => {
    const q = first(req.query), page = pageOf(q.page), filter = Object.hasOwn(FILTERS, q.filter ?? '') ? q.filter! : 'all'
    const where = [FILTERS[filter]], args: unknown[] = []
    if (q.category) { where.push('b.category = ?'); args.push(q.category) }
    const match = q.q ? ftsQuery(q.q) : null
    if (match) { where.push('b.rowid in (select rowid from books_fts where books_fts match ?)'); args.push(match) } else if (q.q?.trim()) where.push('0') // only signs: no book is called that, instead of all of them
    const cond = where.join(' and '), order = filter === 'repeated' ? TITLE : Object.hasOwn(ORDERS, q.sort ?? '') ? ORDERS[q.sort!] : filter === 'sent' ? ORDERS.added : TITLE
    // Which filter it was: an app may ask for one that this server does not know yet.
    const from = `books b left join edits e on e.book_id = b.id left join faults f on f.book_id = b.id`
    const readers = order === ORDERS.readers ? " left join (select book_id, count(*) as n from progress where progress > 0 or finished = 1 group by book_id) n on n.book_id = b.id" : ''
    // First which ones, and only of those the rest.
    const ids = db.prepare(`select b.id from ${from}${readers} where ${cond} order by ${order} limit ? offset ?`).pluck().all(...args, MANAGED_PAGE, page * MANAGED_PAGE) as string[]
    const rows = new Map((db.prepare(`${MANAGED} where b.id in (${ids.map(() => '?').join(',')})`).all(...ids) as any[]).map(r => [r.id, r]))
    return { filter, total: db.prepare(`select count(*) from ${from} where ${cond}`).pluck().get(...args), page, items: ids.map(id => managed(rows.get(id))) }
  })
  app.get('/admin/books/:id', admin, async req => one((req.params as any).id))

  const index = (id: string, title: string) => {
    const r = db.prepare('select rowid, authors, series from books where id = ?').get(id) as any
    db.prepare('delete from books_fts where rowid = ?').run(r.rowid)
    db.prepare('insert into books_fts(rowid, title, authors, series) values (?,?,?,?)').run(r.rowid, title, JSON.parse(r.authors).join(' '), r.series ?? '')
  }
  const COLUMNS = ['title', 'authors', 'author_sort', 'series', 'category', 'description', 'language', 'year'] as const
  const put = (id: string, columns: Record<string, unknown>) => {
    if ('title' in columns || 'author_sort' in columns) {
      const now = db.prepare('select title, author_sort from books where id = ?').get(id) as any
      if (now) columns = { ...columns, ...sortKeys({ title: String(columns.title ?? now.title), author_sort: String(columns.author_sort ?? now.author_sort) }) }
    }
    const names = [...COLUMNS, 'path', 'format', 'size_bytes', 'sort_title', 'sort_author'].filter(c => c in columns)
    if (names.length) db.prepare(`update books set ${names.map(c => `${c} = @${c}`).join(', ')} where id = @id`).run({ ...Object.fromEntries(names.map(c => [c, columns[c]])), id })
  }
  /** Remembers how the book was, the first time it is touched. */
  const begin = (r: any) => {
    // With the words it was found by, which may be more than those of its title.
    const words = db.prepare('select title from books_fts where rowid = (select rowid from books where id = ?)').pluck().get(r.id) as string | undefined
    if (words) r = { ...r, search_title: words }
    db.prepare("insert into edits(book_id, original, updated_at) values (?,?,?) on conflict(book_id) do update set updated_at = excluded.updated_at").run(r.id, JSON.stringify(r), Date.now())
    return db.prepare('select * from edits where book_id = ?').get(r.id) as any
  }

  /** Corrects a book and says how it is called afterwards. Inside a transaction. */
  const correct = (r: any, { hidden, ...body }: z.infer<typeof Edit>): string => {
    const fields: Fields = Object.fromEntries(Object.entries(body).map(([k, v]) => [k, v === '' ? null : v]))
    const e = begin(r), before = JSON.parse(e.original)
    if (Object.keys(fields).length) {
      const all = { ...JSON.parse(e.fields), ...fields }, columns = corrected(before, all)
      db.prepare('update edits set fields = ? where book_id = ?').run(JSON.stringify(all), r.id)
      put(r.id, columns)
      index(r.id, (columns.search_title as string) ?? before.search_title ?? r.title)
    }
    if (hidden !== undefined && r.missing !== 1) {
      db.prepare('update edits set hidden = ? where book_id = ?').run(hidden ? 1 : 0, r.id)
      db.prepare('update books set missing = ? where id = ?').run(hidden ? HIDDEN : 0, r.id)
    }
    return fields.title ?? r.title
  }
  app.patch('/admin/books/:id', admin, async req => {
    const body = Edit.parse(req.body), r = row((req.params as any).id, true)
    db.transaction(() => {
      const title = correct(r, body)
      if (Object.keys(body).some(k => k !== 'hidden')) log(req, 'Editar', title)
      if (body.hidden !== undefined && r.missing !== 1) log(req, body.hidden ? 'Retirar' : 'Publicar', title)
    })()
    return one(r.id)
  })
  const remember = (fields: string[], before: unknown[]) => {
    const undo = Number(db.prepare('insert into batches(fields, before, at) values (?,?,?)').run(JSON.stringify(fields), JSON.stringify(before), Date.now()).lastInsertRowid)
    db.prepare('delete from batches where id <= ?').run(undo - MOST_BATCHES)
    return undo
  }
  /** The same correction for several. All or none. */
  app.post('/admin/books/batch', admin, async req => {
    const { ids, ...body } = Batch.parse(req.body), all = [...new Set(ids)]
    let undo = 0
    db.transaction(() => {
      const before = all.map(id => {
        const r = row(id, true), e = db.prepare('select fields from edits where book_id = ?').pluck().get(id) as string | undefined
        correct(r, body)
        return { id, fields: JSON.parse(e ?? '{}'), missing: r.missing }
      })
      undo = remember(Object.keys(body), before)
      log(req, 'Cambiar varios', String(all.length))
    })()
    return { done: all.length, undo }
  })
  /** Takes back only what that change touched: what has been corrected since stays. */
  app.post('/admin/books/batch/:id/undo', admin, async req => {
    const b = db.prepare('select * from batches where id = ?').get(Number((req.params as any).id)) as any
    if (!b) throw new HttpError(404, 'Ese cambio ya no se puede deshacer')
    const was = JSON.parse(b.before) as { id: string; fields: Record<string, unknown>; missing: number; keys?: string[]; coverV?: number; moved?: [number, number][]; said?: [number, number][]; marks?: string[]; told?: string[]; owns?: [number, number, string][] }[]
    const bare: { id: string; version: number }[] = []
    let done = 0
    db.transaction(() => {
      for (const w of was) {
        const keys = w.keys ?? JSON.parse(b.fields) as string[]
        // What came from the copies put away goes, unless its owner has gone on since.
        for (const [user, at] of w.moved ?? []) db.prepare('delete from progress where user_id = ? and book_id = ? and updated_at = ?').run(user, w.id, at)
        for (const [user, at] of w.said ?? []) db.prepare('delete from reviews where user_id = ? and book_id = ? and updated_at = ?').run(user, w.id, at)
        for (const id of w.marks ?? []) db.prepare('update bookmarks set book_id = ? where id = ?').run(w.id, id)
        for (const id of w.told ?? []) db.prepare('update recommendations set book_id = ? where id = ?').run(w.id, id)
        for (const [user, version, json] of w.owns ?? []) db.prepare('update own set json = ?, version = version + 1, updated_at = ? where user_id = ? and version = ?').run(json, Date.now(), user, version)
        if (w.coverV !== undefined && db.prepare('update books set cover_v = cover_v + 1, own_cover = 0 where id = ? and cover_v = ? and own_cover = 1').run(w.id, w.coverV).changes) {
          bare.push({ id: w.id, version: w.coverV + 1 })
          if (!keys.length) { done++; continue }
        }
        if (!keys.length) continue
        const r = db.prepare('select * from books where id = ?').get(w.id) as any, e = db.prepare('select * from edits where book_id = ?').get(w.id) as any
        // Deleted since, or already left as it was.
        if (!r || !e) continue
        const all = JSON.parse(e.fields), first = JSON.parse(e.original)
        for (const k of keys) if (k !== 'hidden') { if (k in w.fields) all[k] = w.fields[k]; else delete all[k] }
        const columns = corrected(first, all)
        put(r.id, { ...Object.fromEntries(COLUMNS.map(c => [c, first[c]])), ...columns })
        index(r.id, (columns.search_title as string) ?? first.search_title ?? first.title)
        db.prepare('update edits set fields = ?, updated_at = ? where book_id = ?').run(JSON.stringify(all), Date.now(), r.id)
        if (keys.includes('hidden') && r.missing !== 1 && w.missing !== 1) {
          db.prepare('update edits set hidden = ? where book_id = ?').run(w.missing === HIDDEN ? 1 : 0, r.id)
          db.prepare('update books set missing = ? where id = ?').run(w.missing, r.id)
        }
        done++
      }
      db.prepare('delete from batches where id = ?').run(b.id)
      log(req, 'Deshacer varios', String(done))
    })()
    for (const c of bare) { rmSync(join(dataDir, 'portadas', `${c.id}.jpg`), { force: true }); forgetThumbs(dataDir, c.id, c.version) }
    return { done }
  })
  /** As it was before anyone touched it. */
  app.post('/admin/books/:id/restore', admin, async req => {
    const r = row((req.params as any).id, true), e = db.prepare('select * from edits where book_id = ?').get(r.id) as any
    if (!e && !newCover(r)) return one(r.id)
    const sent = r.path.startsWith(SENT), before = e ? JSON.parse(e.original) : r
    // The file it was sent with is gone once there is another: it keeps the one it has.
    // So does one that is no longer in the library's folder: the new file is the only one left.
    const only = !!e?.file && !existsSync(bookFile(booksDir, dataDir, before.path))
    if (sent || only) for (const k of ['path', 'format', 'size_bytes']) delete before[k]
    db.transaction(() => {
      if (e) {
        put(r.id, before)
        index(r.id, before.search_title ?? before.title)
        if (e.hidden && r.missing === HIDDEN) db.prepare('update books set missing = 0 where id = ?').run(r.id)
        if (only) db.prepare("update edits set fields = '{}', hidden = 0 where book_id = ?").run(r.id)
        else { db.prepare('delete from edits where book_id = ?').run(r.id); db.prepare('delete from faults where book_id = ?').run(r.id) }
      }
      if (newCover(r)) db.prepare('update books set cover_v = cover_v + 1, own_cover = 0 where id = ?').run(r.id)
      log(req, 'Dejar como estaba', before.title)
    })()
    if (e?.file && !only) rmSync(bookFile(booksDir, dataDir, e.file), { force: true })
    // One that was sent has no other cover to go back to.
    if (newCover(r)) { rmSync(join(dataDir, 'portadas', `${r.id}.jpg`), { force: true }); forgetThumbs(dataDir, r.id, r.cover_v + 1) }
    return one(r.id)
  })

  async function setCover(id: string, picture: Buffer): Promise<number> {
    mkdirSync(join(dataDir, 'portadas'), { recursive: true })
    const file = join(dataDir, 'portadas', `${id}.jpg`), tmp = `${file}.${randomBytes(4).toString('hex')}.tmp`
    try { await sharp(picture).rotate().resize({ width: 1000, height: 1500, fit: 'inside', withoutEnlargement: true }).flatten({ background: '#fff' }).jpeg({ quality: 86 }).toFile(tmp) } catch { rmSync(tmp, { force: true }); throw new ValidationError('Esa imagen no se puede usar') }
    // It may have been deleted meanwhile.
    try { row(id, true); renameSync(tmp, file) } catch (e) { rmSync(tmp, { force: true }); throw e }
    const version = db.prepare('update books set cover_v = cover_v + 1, own_cover = 1 where id = ? returning cover_v').pluck().get(id) as number
    forgetThumbs(dataDir, id, version)
    return version
  }
  app.put('/admin/books/:id/cover', { ...admin, bodyLimit: 20 * 1_048_576 }, async req => {
    const r = row((req.params as any).id, true)
    await setCover(r.id, await collect(req, 20 * 1_048_576))
    log(req, 'Cambiar portada', r.title)
    return one(r.id)
  })
  async function collect(req: FastifyRequest, most: number): Promise<Buffer> {
    const parts: Buffer[] = []
    let n = 0
    if (!stream(req)) throw new ValidationError('Falta el archivo')
    for await (const c of req.body as any) { n += c.length; if (n > most) throw new HttpError(413, 'El archivo es demasiado grande'); parts.push(c) }
    return Buffer.concat(parts)
  }
  const stream = (req: FastifyRequest) => !!req.body && typeof (req.body as any).pipe === 'function'

  /** Puts what comes in a file of Leer's own, and says what it is. */
  async function receive(req: FastifyRequest): Promise<{ tmp: string; format: 'epub' | 'pdf'; size: number; inside: Inside | null }> {
    if (!stream(req)) throw new ValidationError('Falta el archivo')
    const dir = join(dataDir, 'llegando')
    mkdirSync(dir, { recursive: true })
    const disk = await statfs(dir), free = disk.bavail * disk.bsize - LEAVE_FREE
    const tmp = join(dir, randomBytes(8).toString('hex'))
    let size = 0, head = Buffer.alloc(0)
    try {
      if (Number(req.headers['content-length'] ?? 0) > MOST_BYTES) throw new HttpError(413, 'El archivo es demasiado grande')
      await pipeline(req.body as any, new Transform({
        transform(c, _e, next) {
          size += c.length
          if (head.length < 1024) head = Buffer.concat([head, c]).subarray(0, 1024)
          next(size > MOST_BYTES ? new HttpError(413, 'El archivo es demasiado grande') : size > free ? new HttpError(507, 'No queda espacio en el servidor') : null, c)
        },
      }), createWriteStream(tmp))
      const announced = Number(req.headers['content-length'] ?? size)
      if (!size || size !== announced) throw new ValidationError('El archivo no ha llegado entero')
      const format = head.includes('%PDF') ? 'pdf' : head.subarray(0, 2).toString('latin1') === 'PK' ? 'epub' : null
      if (!format) throw new ValidationError('Solo se admiten libros en epub o PDF')
      const fault = faultOf(tmp, format)
      if (fault) throw new ValidationError(fault)
      return { tmp, format, size, inside: format === 'epub' ? lookInside(tmp) : null }
    } catch (e) { rmSync(tmp, { force: true }); throw e }
  }
  const upload = { ...admin, bodyLimit: MOST_BYTES }
  const similar = (id: string, title: string) => {
    const match = ftsQuery(title)
    return match ? (db.prepare(`${MANAGED} where b.missing = 0 and b.id <> ? and b.rowid in (select rowid from books_fts where books_fts match ?) limit 5`).all(id, match) as any[]).map(managed) : []
  }

  /** A file with no book to its name would take up room for ever. */
  const orDrop = (path: string, work: () => void) => { try { work() } catch (e) { rmSync(bookFile(booksDir, dataDir, path), { force: true }); throw e } }

  /** A new book. It stays hidden until it has been looked over. */
  app.post('/admin/books', upload, async req => {
    const typed = String((req.query as any).name ?? '')
    const { tmp, format, size, inside } = await receive(req)
    const id = randomBytes(8).toString('hex'), path = `${SENT}${id}.${format}`, now = Date.now()
    const name = basename(typed, extname(typed)).replace(/_/g, ' ').trim() || 'Libro sin título'
    const named = inside?.title ? { title: inside.title, authors: inside.authors, series: inside.series ?? null } : describeBook(name, {})
    mkdirSync(join(dataDir, SENT.slice(1)), { recursive: true })
    renameSync(tmp, bookFile(booksDir, dataDir, path))
    const title = named.title.slice(0, 400), sort = sortKeys({ title, author_sort: named.authors.join(' & ') })
    orDrop(path, () => db.transaction(() => {
      db.prepare(`insert into books(id, path, category, title, authors, author_sort, series, description, language, year, format, size_bytes, has_cover, added_at, missing, sort_title, sort_author) values (?,?,?,?,?,?,?,?,?,?,?,?,0,?,?,?,?)`)
        .run(id, path, UNSORTED, title, JSON.stringify(named.authors), named.authors.join(' & '), named.series, inside?.description ?? null, inside?.language ?? null, inside?.year ?? null, format, size, now, HIDDEN, sort.sort_title, sort.sort_author)
      index(id, [...new Set([named.title, name])].join(' '))
      log(req, 'Subir', named.title)
    })())
    if (inside?.cover) { try { await setCover(id, inside.cover) } catch { /* the book is worth more than its cover */ } }
    return { book: one(id), similar: similar(id, named.title) }
  })
  /** Another file for the same book: everyone's place, highlights and lists stay. */
  app.put('/admin/books/:id/file', upload, async req => {
    const id = (req.params as any).id
    row(id, true)
    const { tmp, format, size } = await receive(req)
    // It may have taken minutes: the book may be another by now, or not be there.
    let r: any
    try { r = row(id, true) } catch (e) { rmSync(tmp, { force: true }); throw e }
    const sent = r.path.startsWith(SENT), path = `${sent ? SENT : REPLACED}${r.id}-${randomBytes(5).toString('hex')}.${format}`
    mkdirSync(join(dataDir, sent ? SENT.slice(1) : REPLACED.slice(1)), { recursive: true })
    renameSync(tmp, bookFile(booksDir, dataDir, path))
    orDrop(path, () => db.transaction(() => {
      if (!sent) { begin(r); db.prepare('update edits set file = ? where book_id = ?').run(path, r.id) }
      put(r.id, { path, format, size_bytes: size })
      if (r.missing === 1) db.prepare('update books set missing = 0 where id = ?').run(r.id)
      db.prepare('delete from faults where book_id = ?').run(r.id)
      log(req, 'Cambiar archivo', r.title)
    })())
    if (r.path.startsWith('@')) rmSync(bookFile(booksDir, dataDir, r.path), { force: true })
    return one(r.id)
  })
  /** Only what was sent from the app can be deleted for good: the library's own files are not Leer's. */
  app.delete('/admin/books/:id', admin, async req => {
    const r = row((req.params as any).id, true)
    if (!r.path.startsWith(SENT)) throw new ValidationError('Este libro es de la carpeta de la biblioteca: se puede retirar, no borrar')
    db.transaction(() => {
      const n = db.prepare('select rowid from books where id = ?').pluck().get(r.id)
      db.prepare('delete from books_fts where rowid = ?').run(n)
      for (const t of ['edits', 'faults', 'finds', 'inside', 'reviews', 'reports', 'recommendations']) db.prepare(`delete from ${t} where book_id = ?`).run(r.id)
      db.prepare('delete from books where id = ?').run(r.id)
      log(req, 'Borrar', r.title)
    })()
    rmSync(bookFile(booksDir, dataDir, r.path), { force: true })
    rmSync(join(dataDir, 'portadas', `${r.id}.jpg`), { force: true })
    forgetThumbs(dataDir, r.id, r.cover_v)
    return { ok: true }
  })

  // ---- The whole of it.

  const check = { running: false, done: 0, total: 0, at: undefined as number | undefined }
  /** Opens every book to see whether it can be read, a few at a time so that no one notices. */
  async function checkAll() {
    const all = db.prepare('select id, path, format from books where missing <> 1').all() as any[]
    Object.assign(check, { running: true, done: 0, total: all.length })
    const bad = db.prepare('insert into faults(book_id, reason, found_at) values (?,?,?) on conflict(book_id) do update set reason = excluded.reason'), good = db.prepare('delete from faults where book_id = ?')
    try {
      for (const b of all) {
        if (!db.open) return
        const reason = faultOf(bookFile(booksDir, dataDir, b.path), b.format)
        if (reason) bad.run(b.id, reason, Date.now()); else good.run(b.id)
        check.done++
        await new Promise(r => (check.done % 5 ? setImmediate(r) : setTimeout(r, 10)))
      }
      check.at = Date.now()
    } finally { check.running = false }
  }
  app.post('/admin/check', admin, async req => {
    if (!check.running) { log(req, 'Revisar libros', ''); checkAll().catch(e => console.error('leer: revisión', e)) }
    return check
  })
  const copies = join(dataDir, 'backups')
  app.post('/admin/backup', admin, async req => { const name = await backup(db, copies); log(req, 'Copia de seguridad', name); return { name } })
  app.get('/admin/log', admin, async req => db.prepare('select l.id, l.action, l.detail, l.at, u.username from admin_log l left join users u on u.id = l.user_id where l.id < ? order by l.id desc limit 200').all(Number(first(req.query).before) || Number.MAX_SAFE_INTEGER))

  app.get('/admin/overview', admin, async (req): Promise<Overview> => {
    const n = (sql: string, ...a: unknown[]) => (db.prepare(sql).pluck().get(...a) as number) ?? 0
    const week = Date.now() - 7 * 86_400_000, disk = await statfs(dataDir), last = backups(copies)[0]
    // All in one go through the books, once there is nothing left to wait for.
    const c = db.prepare(`select ${Object.entries(FILTERS).map(([k, f]) => `count(case when ${f} then 1 end) as "${k}"`).join(', ')},
      count(case when b.missing = 0 then 1 end) as books, count(case when b.missing = 0 and b.format = 'epub' then 1 end) as epub, sum(case when b.missing <> 1 then b.size_bytes else 0 end) as bytes
      from books b left join edits e on e.book_id = b.id left join faults f on f.book_id = b.id`).get() as Record<string, number>
    const popular = db.prepare('select r.book_id as id, count(distinct r.user_id) as readers, sum(r.seconds) as s from reading_sessions r join books b on b.id = r.book_id and b.missing = 0 where r.started_at > ? group by r.book_id order by readers desc, s desc limit 5').all(Date.now() - 30 * 86_400_000) as any[]
    const days = db.prepare('select day, sum(seconds) as seconds, count(distinct user_id) as readers, count(distinct book_id) as books from reading_sessions where started_at > ? group by day order by day').all(Date.now() - 30 * 86_400_000) as Overview['days']
    const books = new Map(summariesByIds(db, req.user.id, popular.map(p => p.id)).map(b => [b.id, b]))
    return {
      books: c.books, epub: c.epub, pdf: c.books - c.epub,
      hidden: c.hidden, missing: c.missing, noCover: c.nocover, edited: c.edited, sent: c.sent, faults: c.faults, noAuthor: c.noauthor, noAbout: c.noabout, noYear: c.noyear, noCategory: c.nocategory, unread: c.unread, repeated: c.repeated,
      bytes: c.bytes ?? 0, freeBytes: disk.bavail * disk.bsize,
      users: n('select count(*) from users where active = 1'), activeUsers: n('select count(*) from users where last_seen_at > ?', week), secondsWeek: n('select sum(seconds) from reading_sessions where started_at > ?', week),
      requests: n("select count(*) from requests where status = 'pending'"), reports: n("select count(*) from reports where status = 'pending'"), reviews: n('select count(*) from reviews where removed = 0'),
      ...(last ? { lastBackup: last.slice(5, 15) } : {}), check, days, popular: popular.flatMap(p => { const book = books.get(p.id); return book ? [{ book, readers: p.readers }] : [] }),
    }
  })
  return { log, correct, managedById: one, setCover, remember }
}
