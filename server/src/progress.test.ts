import { beforeEach, describe, expect, test } from 'vitest'
import { makeKit, seedBook, type Kit } from './testkit'

let k: Kit
beforeEach(async () => {
  k = await makeKit()
  seedBook(k.db, { id: 'b1', title: 'Uno' })
  seedBook(k.db, { id: 'b2', title: 'Dos' })
})
const now = () => Date.now()
const put = (who: keyof Kit['tokens'], bookId: string, body: any) => k.req('PUT', `/progress/${bookId}`, k.tokens[who], body)
const get = (who: keyof Kit['tokens'], bookId: string) => k.req('GET', `/progress/${bookId}`, k.tokens[who])

describe('progress', () => {
  test('nothing saved yet is 404', async () => {
    expect((await get('ana', 'b1')).statusCode).toBe(404)
  })

  test('what is saved is what comes back', async () => {
    const pos = { location: 'epubcfi(/6/4!/2)', progress: 0.25, updatedAt: now() - 1000, finished: false }
    const res = await put('ana', 'b1', pos)
    expect(res.statusCode).toBe(200)
    expect(res.json()).toEqual(pos)
    expect((await get('ana', 'b1')).json()).toEqual(pos)
  })

  test('the long places the iPhone app writes are taken', async () => {
    const location = JSON.stringify({ href: 'c1.xhtml', text: { highlight: 'a'.repeat(4000) } })
    expect((await put('ana', 'b1', { location, progress: 0.3, updatedAt: now(), finished: false })).statusCode).toBe(200)
    const mark = { bookId: 'b1', location, label: '', createdAt: now(), color: 'amarillo', text: 'a'.repeat(4000), note: '' }
    expect((await k.req('PUT', '/bookmarks/m1', k.tokens.ana, { id: 'm1', ...mark })).statusCode).toBeLessThan(300)
  })

  test('an older or equal position is refused with 409 and the stored one', async () => {
    const t = now() - 10_000
    const newer = { location: 'B', progress: 0.5, updatedAt: t, finished: false }
    await put('ana', 'b1', newer)
    const older = await put('ana', 'b1', { location: 'A', progress: 0.1, updatedAt: t - 5000, finished: false })
    expect(older.statusCode).toBe(409)
    expect(older.json()).toEqual(newer)
    const same = await put('ana', 'b1', { location: 'C', progress: 0.9, updatedAt: t, finished: false })
    expect(same.statusCode).toBe(409)
    expect((await get('ana', 'b1')).json()).toEqual(newer)
  })

  test('a timestamp far in the future is clamped to server time', async () => {
    const res = await put('ana', 'b1', { location: 'A', progress: 0.1, updatedAt: now() + 3_600_000, finished: false })
    expect(res.statusCode).toBe(200)
    expect(res.json().updatedAt).toBeLessThanOrEqual(now())
    const next = await put('ana', 'b1', { location: 'B', progress: 0.2, updatedAt: now() + 50, finished: false })
    expect(next.statusCode).toBe(200)
  })

  test('each user has their own position', async () => {
    await put('ana', 'b1', { location: 'A', progress: 0.1, updatedAt: now() - 100, finished: false })
    expect((await get('luis', 'b1')).statusCode).toBe(404)
  })

  test('finished_at is set once, kept on later saves, and cleared when un-finished', async () => {
    const t = now() - 100_000
    const finishedAt = () => (k.db.prepare("select finished_at f from progress where book_id = 'b1'").get() as any).f
    await put('ana', 'b1', { location: 'A', progress: 0.5, updatedAt: t, finished: false })
    expect(finishedAt()).toBeNull()
    await put('ana', 'b1', { location: 'Z', progress: 1, updatedAt: t + 1000, finished: true })
    const first = finishedAt()
    expect(first).toBe(t + 1000)
    await put('ana', 'b1', { location: 'Z', progress: 1, updatedAt: t + 2000, finished: true })
    expect(finishedAt()).toBe(first)
    await put('ana', 'b1', { location: 'A', progress: 0, updatedAt: t + 3000, finished: false })
    expect(finishedAt()).toBeNull()
  })

  test('invalid bodies and unknown books are refused', async () => {
    const ok = { location: 'A', progress: 0.5, updatedAt: now() - 100, finished: false }
    expect((await put('ana', 'b1', { ...ok, progress: 1.5 })).statusCode).toBe(400)
    expect((await put('ana', 'b1', { ...ok, progress: -0.1 })).statusCode).toBe(400)
    expect((await put('ana', 'b1', { ...ok, location: 'x'.repeat(8001) })).statusCode).toBe(400)
    expect((await put('ana', 'b1', { location: 'A' })).statusCode).toBe(400)
    expect((await put('ana', 'nope', ok)).statusCode).toBe(404)
    expect((await k.req('PUT', '/progress/b1', undefined, ok)).statusCode).toBe(401)
  })
})

describe('bookmarks', () => {
  const bm = (id: string, bookId = 'b1') => ({ id, bookId, location: `loc-${id}`, label: `Marca ${id}`, createdAt: 1000 })

  test('saving twice keeps one; listing is per book and per user, oldest first', async () => {
    await k.req('PUT', '/bookmarks/m1', k.tokens.ana, bm('m1'))
    await k.req('PUT', '/bookmarks/m1', k.tokens.ana, { ...bm('m1'), label: 'Cambiada' })
    await k.req('PUT', '/bookmarks/m2', k.tokens.ana, { ...bm('m2'), createdAt: 500 })
    await k.req('PUT', '/bookmarks/m3', k.tokens.ana, bm('m3', 'b2'))
    await k.req('PUT', '/bookmarks/m4', k.tokens.luis, bm('m4'))
    const mine = (await k.req('GET', '/books/b1/bookmarks', k.tokens.ana)).json()
    expect(mine).toEqual([{ ...bm('m2'), createdAt: 500 }, { ...bm('m1'), label: 'Cambiada' }])
  })

  test('a highlight keeps its colour, its text and its note, and the note can change', async () => {
    const h = { ...bm('h1'), color: 'verde', text: 'La luz del faro', note: '' }
    await k.req('PUT', '/bookmarks/h1', k.tokens.ana, h)
    await k.req('PUT', '/bookmarks/h1', k.tokens.ana, { ...h, note: 'Volver a esto' })
    await k.req('PUT', '/bookmarks/m1', k.tokens.ana, bm('m1'))
    const list = (await k.req('GET', '/books/b1/bookmarks', k.tokens.ana)).json()
    expect(list).toEqual([{ ...h, note: 'Volver a esto' }, bm('m1')])
    expect((await k.req('PUT', '/bookmarks/h2', k.tokens.ana, { ...bm('h2'), color: 'fucsia' })).statusCode).toBe(400)
  })

  test('nobody can overwrite or delete another user\'s bookmark', async () => {
    await k.req('PUT', '/bookmarks/m1', k.tokens.ana, bm('m1'))
    expect((await k.req('PUT', '/bookmarks/m1', k.tokens.luis, { ...bm('m1'), label: 'Robada' })).statusCode).toBe(404)
    expect((await k.req('DELETE', '/bookmarks/m1', k.tokens.luis)).statusCode).toBe(404)
    expect((await k.req('GET', '/books/b1/bookmarks', k.tokens.ana)).json()[0].label).toBe('Marca m1')
  })

  test('deleting removes it, and deleting again is still fine', async () => {
    await k.req('PUT', '/bookmarks/m1', k.tokens.ana, bm('m1'))
    expect((await k.req('DELETE', '/bookmarks/m1', k.tokens.ana)).statusCode).toBe(200)
    expect((await k.req('GET', '/books/b1/bookmarks', k.tokens.ana)).json()).toEqual([])
    expect((await k.req('DELETE', '/bookmarks/m1', k.tokens.ana)).statusCode).toBe(200)
  })

  test('the id in the address must match the body, and the book must exist', async () => {
    expect((await k.req('PUT', '/bookmarks/otro', k.tokens.ana, bm('m1'))).statusCode).toBe(400)
    expect((await k.req('PUT', '/bookmarks/m9', k.tokens.ana, bm('m9', 'nope'))).statusCode).toBe(404)
  })
})

describe('settings', () => {
  test('empty at first, then whatever was saved, per user', async () => {
    expect((await k.req('GET', '/settings', k.tokens.ana)).json()).toEqual({})
    await k.req('PUT', '/settings', k.tokens.ana, { reader: { fontSize: 19, theme: 'sepia' } })
    expect((await k.req('GET', '/settings', k.tokens.ana)).json()).toEqual({ reader: { fontSize: 19, theme: 'sepia' } })
    expect((await k.req('GET', '/settings', k.tokens.luis)).json()).toEqual({})
  })

  test('oversized or non-object settings are refused', async () => {
    expect((await k.req('PUT', '/settings', k.tokens.ana, { blob: 'x'.repeat(17_000) })).statusCode).toBe(400)
    expect((await k.req('PUT', '/settings', k.tokens.ana, [1, 2])).statusCode).toBe(400)
  })
})
