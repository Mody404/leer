import type { FastifyInstance } from 'fastify'
import { z } from 'zod'
import type { Recap } from '../../../shared/api'
import type { Ctx } from '../app'
import { addDays, isDay, periodRange, streak } from '../recap'
import { summariesByIds } from './catalog'

const Query = z.object({
  period: z.enum(['week', 'month', 'year']),
  date: z.string().refine(isDay),
  tz: z.coerce.number().int().min(-840).max(840).default(0), // minutes east of UTC
})
const MIN_DAY_SECONDS = 60

export default function recapRoutes(app: FastifyInstance, { db, auth }: Ctx) {
  app.get('/recap', { preHandler: auth.requireUser }, async (req): Promise<Recap> => {
    const { period, date, tz } = Query.parse(req.query)
    const { from, to } = periodRange(period, date)
    const uid = req.user.id

    const perDay = db.prepare('select day, sum(seconds) s from reading_sessions where user_id = ? and day between ? and ? group by day order by day').all(uid, from, to) as { day: string; s: number }[]
    const readDays = db.prepare('select day from reading_sessions where user_id = ? and day <= ? group by day having sum(seconds) >= ?').pluck().all(uid, date, MIN_DAY_SECONDS) as string[]

    const fromMs = Date.parse(`${from}T00:00:00Z`) - tz * 60_000
    const toMs = Date.parse(`${addDays(to, 1)}T00:00:00Z`) - tz * 60_000
    const finishedIds = db.prepare('select book_id from progress where user_id = ? and finished = 1 and finished_at >= ? and finished_at < ? order by finished_at').pluck().all(uid, fromMs, toMs) as string[]

    const perBook = db.prepare(`select b.id, b.title, b.authors, b.category, sum(r.seconds) s from reading_sessions r join books b on b.id = r.book_id
      where r.user_id = ? and r.day between ? and ? group by r.book_id`).all(uid, from, to) as { id: string; title: string; authors: string; category: string; s: number }[]
    const authors = new Map<string, number>()
    const categories = new Map<string, number>()
    for (const row of perBook) {
      for (const a of JSON.parse(row.authors) as string[]) authors.set(a, (authors.get(a) ?? 0) + row.s)
      categories.set(row.category, (categories.get(row.category) ?? 0) + row.s)
    }
    const top = (m: Map<string, number>) => [...m].map(([name, seconds]) => ({ name, seconds }))
      .sort((a, b) => b.seconds - a.seconds || a.name.localeCompare(b.name, 'es')).slice(0, 5)

    const topBook = [...perBook].sort((a, b) => b.s - a.s || a.title.localeCompare(b.title, 'es'))[0]

    return {
      period, from, to,
      seconds: perDay.reduce((n, d) => n + d.s, 0),
      daysRead: perDay.filter(d => d.s >= MIN_DAY_SECONDS).map(d => d.day),
      streakDays: streak(readDays, date),
      booksFinished: summariesByIds(db, uid, finishedIds),
      topAuthors: top(authors),
      topCategories: top(categories),
      topBook: topBook ? { id: topBook.id, title: topBook.title, seconds: topBook.s } : null,
    }
  })
}
