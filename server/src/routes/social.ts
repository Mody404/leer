import type { FastifyInstance } from 'fastify'
import type Database from 'better-sqlite3'
import { z } from 'zod'
import type { BookRequest, Recommendation } from '../../../shared/api'
import type { Ctx } from '../app'
import { HttpError, ValidationError } from '../errors'
import { first, note } from '../library'
import { sortKey } from '../order'
import { ftsQuery, summariesByIds } from './catalog'
import { fold, people, placeOf, volumeOf } from '../titles'

const Id = z.string().min(1).max(64)
/** Pictures only from the two catalogues the app looks books up in. */
const Cover = z.string().max(500).regex(/^https:\/\/(covers\.openlibrary\.org|[a-z0-9-]+\.mzstatic\.com)\//)
const RequestBody = z.object({
  id: Id,
  kind: z.enum(['book', 'series']),
  title: z.string().trim().min(1).max(300),
  authors: z.array(z.string().max(200)).max(10),
  year: z.number().int().min(-3000).max(3000).optional(),
  cover: Cover.optional(),
  note: z.string().max(500).optional(),
})
const Answer = z.object({ status: z.enum(['pending', 'done', 'refused']), reply: z.string().max(500).optional() })
const RecommendBody = z.object({ id: Id, to: z.number().int(), bookId: Id, note: z.string().max(500).optional() })
const OwnBody = z.object({ base: z.number().int().nonnegative(), data: z.record(z.string(), z.unknown()) })
const MOST_PENDING = 50
const OWN_LIMIT = 16 * 1_048_576
const JSON_TYPE = 'application/json; charset=utf-8'

/** The book asked for, once it is in the library. In doubt, none. */
function arrived(db: Database.Database, title: string, authors: string[]): string | undefined {
  const query = ftsQuery(title)
  if (!query) return undefined
  const wanted = people(authors)
  // "Faros 2" is also the second of Faros, however it is called.
  const asked = volumeOf(title), key = fold(asked.name)
  const nth = (r: any) => { if (asked.from === undefined || !r.series) return false; const p = placeOf(r); return p.key === key && p.from !== undefined && p.from <= asked.from && p.to! >= asked.from }
  const its = (r: any) => {
    if (fold(r.title) !== fold(title) && !nth(r)) return false
    const names = people(JSON.parse(r.authors))
    return !wanted.size || [...wanted].filter(w => names.has(w)).length >= Math.min(2, wanted.size, names.size || 1)
  }
  // Those called just so first: words in many titles could leave it out of the ones looked at.
  const same = (db.prepare('select id, title, authors, series from books where missing = 0 and sort_title = ?').all(sortKey(title)) as any[]).find(its)
  return (same ?? (db.prepare('select b.id, b.title, b.authors, b.series from books_fts f join books b on b.rowid = f.rowid where books_fts match ? and b.missing = 0 limit 200').all(query) as any[]).find(its))?.id
}

export default function socialRoutes(app: FastifyInstance, { db, auth }: Ctx) {
  const pre = { preHandler: auth.requireUser }, admin = { preHandler: auth.requireAdmin }

  const LIST = 'select r.*, u.username from requests r join users u on u.id = r.user_id'
  const shape = (r: any, named = false): BookRequest => ({
    id: r.id, kind: r.kind, title: r.title, authors: JSON.parse(r.authors), status: r.status, createdAt: r.created_at,
    ...(r.year != null ? { year: r.year } : {}), ...(r.cover ? { cover: r.cover } : {}), ...(r.note ? { note: r.note } : {}),
    ...(r.reply ? { reply: r.reply } : {}), ...(r.book_id ? { bookId: r.book_id } : {}), ...(named ? { username: r.username } : {}),
  })
  /** What was asked for may have come in the meantime. */
  const settle = (rows: any[]) => {
    for (const r of rows) {
      if (r.status !== 'pending' || r.kind !== 'book') continue
      const id = arrived(db, r.title, JSON.parse(r.authors))
      if (!id) continue
      db.prepare("update requests set status = 'done', book_id = ?, updated_at = ? where id = ?").run(id, Date.now(), r.id)
      r.status = 'done'; r.book_id = id
    }
    return rows
  }

  app.get('/requests', pre, async req => settle(db.prepare(`${LIST} where r.user_id = ? order by r.created_at desc, r.rowid desc`).all(req.user.id) as any[]).map(r => shape(r)))

  app.put('/requests/:id', pre, async req => {
    const body = RequestBody.parse(req.body)
    if (body.id !== (req.params as any).id) throw new ValidationError('Datos no válidos')
    const owner = db.prepare('select user_id from requests where id = ?').pluck().get(body.id)
    if (owner !== undefined && owner !== req.user.id) throw new HttpError(404, 'Esa petición no existe')
    const pending = db.prepare(`${LIST} where r.user_id = ? and r.status = 'pending'`).all(req.user.id) as any[]
    const same = pending.find(r => r.id === body.id || (r.kind === body.kind && fold(r.title) === fold(body.title) && fold(JSON.parse(r.authors).join(' ')) === fold(body.authors.join(' '))))
    if (same) return shape(same)
    if (owner === undefined) {
      if (pending.length >= MOST_PENDING) throw new ValidationError(`Ya tienes ${MOST_PENDING} peticiones pendientes`)
      const now = Date.now()
      db.prepare('insert into requests(id, user_id, kind, title, authors, year, cover, note, status, created_at, updated_at) values (?,?,?,?,?,?,?,?,?,?,?)')
        .run(body.id, req.user.id, body.kind, body.title, JSON.stringify(body.authors), body.year ?? null, body.cover ?? null, body.note ?? null, 'pending', now, now)
    }
    return shape(db.prepare(`${LIST} where r.id = ?`).get(body.id))
  })

  app.delete('/requests/:id', pre, async req => {
    db.prepare('delete from requests where id = ? and user_id = ?').run((req.params as any).id, req.user.id)
    return { ok: true }
  })

  app.get('/admin/requests', admin, async () => settle(db.prepare(`${LIST} order by r.status = 'pending' desc, r.created_at desc, r.rowid desc limit 500`).all() as any[]).map(r => shape(r, true)))

  app.patch('/admin/requests/:id', admin, async req => {
    const id = (req.params as any).id, body = Answer.parse(req.body)
    const title = db.prepare('select title from requests where id = ?').pluck().get(id) as string
    const done = db.prepare('update requests set status = ?, reply = ?, updated_at = ? where id = ?').run(body.status, body.reply ?? null, Date.now(), id)
    if (!done.changes) throw new HttpError(404, 'Esa petición no existe')
    note(db, req.user.id, 'Contestar petición', title)
    return shape(db.prepare(`${LIST} where r.id = ?`).get(id), true)
  })

  // Lists, stars, words and tastes. The app makes sense of them; here they are only kept.
  const version = (user: number) => (db.prepare('select version from own where user_id = ?').pluck().get(user) as number | undefined) ?? 0
  /** As it is kept, without going through it: it may be long. */
  const own = (user: number) => {
    const r = db.prepare('select version, json from own where user_id = ?').get(user) as { version: number; json: string } | undefined
    return `{"version":${r?.version ?? 0},"data":${r?.json ?? 'null'}}`
  }
  app.get('/own', pre, async (req, reply) => {
    // Whoever says which one they have only gets another.
    const { have } = first(req.query), now = version(req.user.id)
    if (have && /^\d+$/.test(have) && Number(have) === now) return { version: now, data: null }
    return reply.type(JSON_TYPE).send(own(req.user.id))
  })
  app.put('/own', {
    ...pre, bodyLimit: OWN_LIMIT,
    errorHandler: (e: any, _req, reply) => { if (e.statusCode === 413) reply.status(413).send({ message: 'Tus listas y opiniones ocupan demasiado' }); else throw e },
  }, async (req, reply) => {
    const body = OwnBody.parse(req.body), now = { version: version(req.user.id) }
    // Another device wrote first: it gets what there is, to put both together.
    if (now.version !== body.base) return reply.status(409).type(JSON_TYPE).send(own(req.user.id))
    db.prepare(`insert into own(user_id, json, version, updated_at) values (?,?,?,?)
      on conflict(user_id) do update set json = excluded.json, version = excluded.version, updated_at = excluded.updated_at`)
      .run(req.user.id, JSON.stringify(body.data), now.version + 1, Date.now())
    return { version: now.version + 1 }
  })

  app.get('/people', pre, async req => db.prepare('select id, username from users where active = 1 and id <> ? order by username').all(req.user.id))

  app.get('/recommendations', pre, async (req): Promise<Recommendation[]> => {
    const rows = db.prepare('select r.*, u.username from recommendations r join users u on u.id = r.from_user join books b on b.id = r.book_id and b.missing = 0 where r.to_user = ? order by r.created_at desc limit 100').all(req.user.id) as any[]
    const books = new Map(summariesByIds(db, req.user.id, [...new Set(rows.map(r => r.book_id as string))]).map(b => [b.id, b]))
    return rows.flatMap(r => { const book = books.get(r.book_id); return book ? [{ id: r.id, from: r.username, book, createdAt: r.created_at, ...(r.note ? { note: r.note } : {}) }] : [] })
  })
  app.put('/recommendations/:id', pre, async req => {
    const body = RecommendBody.parse(req.body)
    if (body.id !== (req.params as any).id) throw new ValidationError('Datos no válidos')
    if (!db.prepare('select 1 from books where id = ? and missing = 0').get(body.bookId)) throw new HttpError(404, 'Ese libro no existe')
    if (body.to === req.user.id || !db.prepare('select 1 from users where id = ? and active = 1').get(body.to)) throw new HttpError(404, 'Esa persona no existe')
    // The same book again to the same person only changes the words.
    db.prepare('delete from recommendations where from_user = ? and to_user = ? and book_id = ? and id <> ?').run(req.user.id, body.to, body.bookId, body.id)
    db.prepare('insert into recommendations(id, from_user, to_user, book_id, note, created_at) values (?,?,?,?,?,?) on conflict(id) do nothing')
      .run(body.id, req.user.id, body.to, body.bookId, body.note ?? null, Date.now())
    return { ok: true }
  })
  /** Only whoever received it puts it away. */
  app.delete('/recommendations/:id', pre, async req => {
    db.prepare('delete from recommendations where id = ? and to_user = ?').run((req.params as any).id, req.user.id)
    return { ok: true }
  })
}
