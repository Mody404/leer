import { beforeEach, describe, expect, test } from 'vitest'
import { periodRange, streak } from './recap'
import { makeKit, seedBook, seedProgress, type Kit } from './testkit'

describe('periodRange', () => {
  test('a week runs Monday to Sunday', () => {
    expect(periodRange('week', '2026-12-16')).toEqual({ from: '2026-12-14', to: '2026-12-20' })
    expect(periodRange('week', '2026-12-14')).toEqual({ from: '2026-12-14', to: '2026-12-20' })
    expect(periodRange('week', '2026-12-20')).toEqual({ from: '2026-12-14', to: '2026-12-20' })
  })
  test('a week can cross a year boundary', () => {
    expect(periodRange('week', '2027-01-01')).toEqual({ from: '2026-12-28', to: '2027-01-03' })
  })
  test('a month ends on its real last day', () => {
    expect(periodRange('month', '2026-02-10')).toEqual({ from: '2026-02-01', to: '2026-02-28' })
    expect(periodRange('month', '2028-02-10')).toEqual({ from: '2028-02-01', to: '2028-02-29' })
    expect(periodRange('month', '2026-12-31')).toEqual({ from: '2026-12-01', to: '2026-12-31' })
  })
  test('a year is the calendar year', () => {
    expect(periodRange('year', '2026-06-15')).toEqual({ from: '2026-01-01', to: '2026-12-31' })
  })
})

describe('streak', () => {
  test('counts consecutive days ending today', () => {
    expect(streak(['2026-12-13', '2026-12-14', '2026-12-15'], '2026-12-15')).toBe(3)
  })
  test('if today is not read yet, counts up to yesterday', () => {
    expect(streak(['2026-12-13', '2026-12-14'], '2026-12-15')).toBe(2)
  })
  test('a gap cuts it', () => {
    expect(streak(['2026-12-10', '2026-12-11', '2026-12-13', '2026-12-14'], '2026-12-14')).toBe(2)
  })
  test('nothing recent is zero', () => {
    expect(streak([], '2026-12-15')).toBe(0)
    expect(streak(['2026-12-10'], '2026-12-15')).toBe(0)
  })
  test('crosses month and year boundaries; order and repeats do not matter', () => {
    expect(streak(['2027-01-01', '2026-12-31', '2026-12-30', '2026-12-31'], '2027-01-01')).toBe(3)
  })
})

describe('sessions and recap', () => {
  let k: Kit
  let n = 0
  const T0 = Date.UTC(2026, 11, 15, 10, 0, 0)
  const sess = (o: Partial<{ id: string; bookId: string; day: string; seconds: number; span: number; startedAt: number }> = {}) => {
    const seconds = o.seconds ?? 600
    const startedAt = o.startedAt ?? T0
    return {
      id: o.id ?? `s${n++}`, bookId: o.bookId ?? 'q', day: o.day ?? '2026-12-15', startedAt,
      endedAt: startedAt + (o.span ?? seconds) * 1000, seconds, progressFrom: 0.1, progressTo: 0.2,
    }
  }
  const post = (who: keyof Kit['tokens'], list: any[]) => k.req('POST', '/sessions', k.tokens[who], list)
  const recap = async (qs: string, who: keyof Kit['tokens'] = 'ana') => (await k.req('GET', `/recap?${qs}`, k.tokens[who])).json()

  beforeEach(async () => {
    k = await makeKit()
    n = 0
    seedBook(k.db, { id: 'q', title: 'Quijote', authors: ['Miguel de Cervantes'], category: 'Clásicos' })
    seedBook(k.db, { id: 'z', title: 'Zorro', authors: ['Isabel Allende', 'Otra Autora'], category: 'Aventura' })
  })

  test('uploading the same batch twice does not count the time twice', async () => {
    const batch = [sess({ id: 'a' }), sess({ id: 'b', seconds: 300 })]
    expect((await post('ana', batch)).json()).toEqual({ saved: 2 })
    expect((await post('ana', batch)).json()).toEqual({ saved: 0 })
    expect((await recap('period=week&date=2026-12-15')).seconds).toBe(900)
  })

  test('a repeated id never changes what was first saved', async () => {
    await post('ana', [sess({ id: 'a', seconds: 600 })])
    await post('ana', [sess({ id: 'a', seconds: 5000, span: 5000 })])
    expect((await recap('period=week&date=2026-12-15')).seconds).toBe(600)
  })

  test('implausible sessions are dropped silently, good ones in the same batch are kept', async () => {
    const res = await post('ana', [
      sess({ seconds: 5 }),
      sess({ seconds: 7 * 3600 }),
      sess({ seconds: 600, span: 60 }),
      sess({ day: '15/12/2026' }),
      sess({ bookId: 'nope' }),
      sess({ seconds: 120 }),
    ])
    expect(res.statusCode).toBe(200)
    expect(res.json()).toEqual({ saved: 1 })
    expect((await recap('period=week&date=2026-12-15')).seconds).toBe(120)
  })

  test('a batch over 200 or a non-list is refused', async () => {
    expect((await post('ana', Array.from({ length: 201 }, () => sess()))).statusCode).toBe(400)
    expect((await k.req('POST', '/sessions', k.tokens.ana, { nope: 1 })).statusCode).toBe(400)
  })

  test('a day counts as read from 60 seconds in total', async () => {
    await post('ana', [sess({ day: '2026-12-14', seconds: 59 }), sess({ day: '2026-12-15', seconds: 30 }), sess({ day: '2026-12-15', seconds: 30 })])
    const r = await recap('period=week&date=2026-12-15')
    expect(r.daysRead).toEqual(['2026-12-15'])
    expect(r.seconds).toBe(119)
  })

  test('only the asker\'s sessions and only the period count', async () => {
    await post('ana', [sess({ day: '2026-12-15', seconds: 100 }), sess({ day: '2026-12-07', seconds: 200 }), sess({ day: '2026-11-30', seconds: 400 })])
    await post('luis', [sess({ day: '2026-12-15', seconds: 9000 })])
    expect((await recap('period=week&date=2026-12-15')).seconds).toBe(100)
    expect((await recap('period=month&date=2026-12-15')).seconds).toBe(300)
    expect((await recap('period=year&date=2026-12-15')).seconds).toBe(700)
    const r = await recap('period=month&date=2026-12-15')
    expect(r).toMatchObject({ period: 'month', from: '2026-12-01', to: '2026-12-31' })
  })

  test('the streak reaches back before the period and ends at the asked date', async () => {
    await post('ana', ['2026-12-12', '2026-12-13', '2026-12-14', '2026-12-15'].map(day => sess({ day })))
    expect((await recap('period=week&date=2026-12-15')).streakDays).toBe(4)
    expect((await recap('period=week&date=2026-12-16')).streakDays).toBe(4)
    expect((await recap('period=week&date=2026-12-17')).streakDays).toBe(0)
  })

  test('finished books respect the period and the user', async () => {
    seedProgress(k.db, k.ids.ana, 'q', 1, 1, true, Date.UTC(2026, 11, 15, 12))
    seedProgress(k.db, k.ids.ana, 'z', 1, 1, true, Date.UTC(2026, 10, 2, 12))
    seedProgress(k.db, k.ids.luis, 'z', 1, 1, true, Date.UTC(2026, 11, 15, 12))
    expect((await recap('period=week&date=2026-12-15')).booksFinished.map((b: any) => b.title)).toEqual(['Quijote'])
    expect((await recap('period=year&date=2026-12-15')).booksFinished.map((b: any) => b.title).sort()).toEqual(['Quijote', 'Zorro'])
  })

  test('top authors and categories are ranked by time, co-authors each get the time', async () => {
    await post('ana', [sess({ bookId: 'q', seconds: 1000 }), sess({ bookId: 'z', seconds: 400 })])
    const r = await recap('period=week&date=2026-12-15')
    expect(r.topAuthors).toEqual([
      { name: 'Miguel de Cervantes', seconds: 1000 },
      { name: 'Isabel Allende', seconds: 400 },
      { name: 'Otra Autora', seconds: 400 },
    ])
    expect(r.topCategories).toEqual([{ name: 'Clásicos', seconds: 1000 }, { name: 'Aventura', seconds: 400 }])
  })

  test('the book with most reading time in the period is named, for the asker only', async () => {
    await post('ana', [sess({ bookId: 'q', seconds: 300 }), sess({ bookId: 'z', seconds: 500 }), sess({ bookId: 'z', seconds: 200 }), sess({ bookId: 'q', seconds: 5000, day: '2026-11-02' })])
    await post('luis', [sess({ bookId: 'q', seconds: 9000 })])
    expect((await recap('period=week&date=2026-12-15')).topBook).toEqual({ id: 'z', title: 'Zorro', seconds: 700 })
    expect((await recap('period=year&date=2026-12-15')).topBook).toEqual({ id: 'q', title: 'Quijote', seconds: 5300 })
  })

  test('an empty period is zeros and empty lists; bad parameters are 400', async () => {
    expect(await recap('period=week&date=2026-12-15')).toEqual({
      period: 'week', from: '2026-12-14', to: '2026-12-20', seconds: 0, daysRead: [], streakDays: 0,
      booksFinished: [], topAuthors: [], topCategories: [], topBook: null,
    })
    expect((await k.req('GET', '/recap?period=decade&date=2026-12-15', k.tokens.ana)).statusCode).toBe(400)
    expect((await k.req('GET', '/recap?period=week&date=ayer', k.tokens.ana)).statusCode).toBe(400)
    expect((await k.req('GET', '/recap?period=week&date=2026-12-15')).statusCode).toBe(401)
  })
})
