import type { FastifyInstance } from 'fastify'
import { z } from 'zod'
import type { Ctx } from '../app'
import { ValidationError } from '../errors'
import { isDay } from '../recap'

const Session = z.object({
  id: z.string().min(1).max(64),
  bookId: z.string().min(1).max(64),
  day: z.string().refine(isDay),
  startedAt: z.number().int().positive(),
  endedAt: z.number().int().positive(),
  seconds: z.number().int().min(10).max(21_600),
  progressFrom: z.number().min(0).max(1),
  progressTo: z.number().min(0).max(1),
})

export default function sessionRoutes(app: FastifyInstance, { db, auth }: Ctx) {
  app.post('/sessions', { preHandler: auth.requireUser }, async req => {
    if (!Array.isArray(req.body) || req.body.length > 200) throw new ValidationError('Datos no válidos')
    const bookExists = db.prepare('select 1 from books where id = ?')
    const insert = db.prepare(`insert or ignore into reading_sessions(id, user_id, book_id, day, started_at, ended_at, seconds, progress_from, progress_to)
      values (?,?,?,?,?,?,?,?,?)`)
    let saved = 0
    db.transaction(() => {
      for (const raw of req.body as unknown[]) {
        const p = Session.safeParse(raw)
        if (!p.success) continue
        const s = p.data
        if (s.seconds > (s.endedAt - s.startedAt) / 1000 + 5) continue
        if (!bookExists.get(s.bookId)) continue
        saved += insert.run(s.id, req.user.id, s.bookId, s.day, s.startedAt, s.endedAt, s.seconds, s.progressFrom, s.progressTo).changes
      }
    })()
    return { saved }
  })
}
