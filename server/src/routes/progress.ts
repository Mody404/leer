import type { FastifyInstance } from 'fastify'
import { z } from 'zod'
import { HIGHLIGHT_COLORS, type Bookmark, type Position } from '../../../shared/api'
import type { Ctx } from '../app'
import { HttpError, ValidationError } from '../errors'

const PositionBody = z.object({
  location: z.string().max(8000),
  progress: z.number().min(0).max(1),
  updatedAt: z.number().int().positive(),
  finished: z.boolean(),
})
const BookmarkBody = z.object({
  id: z.string().min(1).max(64),
  bookId: z.string().min(1).max(64),
  location: z.string().min(1).max(8000),
  label: z.string().max(300),
  createdAt: z.number().int().nonnegative(),
  color: z.enum(HIGHLIGHT_COLORS).optional(),
  text: z.string().max(5000).optional(),
  note: z.string().max(5000).optional(),
})
const FUTURE_SLACK = 5 * 60_000

const toPosition = (r: any): Position => ({ location: r.location, progress: r.progress, updatedAt: r.updated_at, finished: !!r.finished })

export default function progressRoutes(app: FastifyInstance, { db, auth }: Ctx) {
  const pre = { preHandler: auth.requireUser }
  const needBook = (id: string) => {
    if (!db.prepare('select 1 from books where id = ?').get(id)) throw new HttpError(404, 'Ese libro no existe')
  }
  const stored = (userId: number, bookId: string) => db.prepare('select * from progress where user_id = ? and book_id = ?').get(userId, bookId) as any

  app.get('/progress/:bookId', pre, async req => {
    const row = stored(req.user.id, (req.params as any).bookId)
    if (!row) throw new HttpError(404, 'Sin progreso')
    return toPosition(row)
  })

  app.put('/progress/:bookId', pre, async (req, reply) => {
    const { bookId } = req.params as { bookId: string }
    const body = PositionBody.parse(req.body)
    needBook(bookId)
    const now = Date.now()
    const updatedAt = body.updatedAt > now + FUTURE_SLACK ? now : body.updatedAt
    const prev = stored(req.user.id, bookId)
    if (prev && updatedAt <= prev.updated_at) return reply.status(409).send(toPosition(prev))
    const finishedAt = body.finished ? (prev?.finished_at ?? updatedAt) : null
    db.prepare(`insert into progress(user_id, book_id, location, progress, updated_at, finished, finished_at) values (?,?,?,?,?,?,?)
      on conflict(user_id, book_id) do update set location = excluded.location, progress = excluded.progress,
        updated_at = excluded.updated_at, finished = excluded.finished, finished_at = excluded.finished_at`)
      .run(req.user.id, bookId, body.location, body.progress, updatedAt, body.finished ? 1 : 0, finishedAt)
    return { ...body, updatedAt }
  })

  app.get('/books/:id/bookmarks', pre, async (req): Promise<Bookmark[]> =>
    (db.prepare('select * from bookmarks where user_id = ? and book_id = ? order by created_at, id').all(req.user.id, (req.params as any).id) as any[])
      .map(r => ({ id: r.id, bookId: r.book_id, location: r.location, label: r.label, createdAt: r.created_at,
        ...(r.color ? { color: r.color, text: r.text ?? '', note: r.note ?? '' } : {}) })))

  app.put('/bookmarks/:id', pre, async req => {
    const body = BookmarkBody.parse(req.body)
    if (body.id !== (req.params as any).id) throw new ValidationError('Datos no válidos')
    needBook(body.bookId)
    const owner = db.prepare('select user_id from bookmarks where id = ?').pluck().get(body.id)
    if (owner !== undefined && owner !== req.user.id) throw new HttpError(404, 'Ese marcador no existe')
    db.prepare(`insert into bookmarks(id, user_id, book_id, location, label, created_at, color, text, note) values (?,?,?,?,?,?,?,?,?)
      on conflict(id) do update set book_id = excluded.book_id, location = excluded.location, label = excluded.label, created_at = excluded.created_at,
        color = excluded.color, text = excluded.text, note = excluded.note`)
      .run(body.id, req.user.id, body.bookId, body.location, body.label, body.createdAt, body.color ?? null, body.text ?? null, body.note ?? null)
    return body
  })

  app.delete('/bookmarks/:id', pre, async req => {
    const id = (req.params as any).id
    const owner = db.prepare('select user_id from bookmarks where id = ?').pluck().get(id)
    if (owner !== undefined && owner !== req.user.id) throw new HttpError(404, 'Ese marcador no existe')
    db.prepare('delete from bookmarks where id = ? and user_id = ?').run(id, req.user.id)
    return { ok: true }
  })

  app.get('/settings', pre, async req => {
    const json = db.prepare('select json from settings where user_id = ?').pluck().get(req.user.id) as string | undefined
    return json ? JSON.parse(json) : {}
  })

  app.put('/settings', pre, async req => {
    const body = req.body
    if (!body || typeof body !== 'object' || Array.isArray(body)) throw new ValidationError('Datos no válidos')
    const json = JSON.stringify(body)
    if (Buffer.byteLength(json) > 16_384) throw new ValidationError('Ajustes demasiado grandes')
    db.prepare(`insert into settings(user_id, json, updated_at) values (?,?,?)
      on conflict(user_id) do update set json = excluded.json, updated_at = excluded.updated_at`).run(req.user.id, json, Date.now())
    return { ok: true }
  })
}
