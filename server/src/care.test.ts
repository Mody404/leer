import sharp from 'sharp'
import { afterEach, beforeEach, describe, expect, test } from 'vitest'
import { Busy, find, plain, type Get } from './finder'
import { makeKit, seedBook, seedProgress, type Kit } from './testkit'
import { isSame, placeOf, volumeOf } from './titles'

const picture = (w = 600, h = 900) => sharp({ create: { width: w, height: h, channels: 3, background: '#357' } }).jpeg().toBuffer()
const ART = 'https://is1-ssl.mzstatic.com/image/thumb/x/100x100bb.jpg'
let k: Kit, asked: string[], answer: (url: string) => unknown
const get: Get = async url => {
  asked.push(url)
  const a = answer(url)
  if (a instanceof Error) throw a
  return Buffer.isBuffer(a) ? a : Buffer.from(JSON.stringify(a ?? {}))
}
beforeEach(async () => {
  asked = []; answer = () => ({})
  k = await makeKit({ get, pace: 0, rest: 0 })
})
afterEach(() => k.app.close())
const jefa = (m: string, u: string, b?: unknown) => k.req(m, u, k.tokens.jefa, b)
const finds = async () => (await jefa('GET', '/admin/finds')).json()
const look = async () => { await jefa('POST', '/admin/finds/look'); for (let i = 0; i < 400; i++) { const s = await finds(); if (!s.running) return s; await new Promise(r => setTimeout(r, 10)) } throw new Error('sigue buscando') }
const row = (id: string) => k.db.prepare('select * from books where id = ?').get(id) as any

describe('titles', () => {
  test('which of its series a book is', () => {
    expect(volumeOf('Faros, libro 2')).toEqual({ name: 'Faros', from: 2, to: 2 })
    expect(volumeOf('Inspectora Lottie Parker #14')).toEqual({ name: 'Inspectora Lottie Parker', from: 14, to: 14 })
    expect(volumeOf('Faros 1-3')).toEqual({ name: 'Faros', from: 1, to: 3 })
    expect(volumeOf('Faros III')).toEqual({ name: 'Faros', from: 3, to: 3 })
    expect(volumeOf('Faros')).toEqual({ name: 'Faros' })
    expect(volumeOf('1984')).toEqual({ name: '1984' })
    expect(placeOf({ series: 'Faros', title: 'La luz 2' })).toMatchObject({ key: 'faros', from: 2 })
  })
  test('in doubt it is another book', () => {
    const b = { title: 'El faro', authors: ['Ana Ruiz'] }
    expect(isSame('El Faro', ['Ruiz, Ana'], b)).toBe(true)
    expect(isSame('El faro: Una novela', ['Ana Ruiz'], b)).toBe(true)
    expect(isSame('El faro', ['Pedro Gil'], b)).toBe(false)
    expect(isSame('El faro', ['Ana Gil'], b)).toBe(false)
    expect(isSame('El faro perdido', ['Ana Ruiz'], b)).toBe(false)
    expect(isSame('Pack El faro', ['Ana Ruiz'], b)).toBe(false)
    expect(isSame('Mar: Norte', ['Ana Ruiz'], { title: 'Mar: Sur', authors: ['Ana Ruiz'] })).toBe(false)
  })
})

describe('what the catalogues say', () => {
  test('only title and author leave, and each thing comes from whoever knows it', async () => {
    answer = u => u.includes('itunes') ? { results: [{ trackName: 'Otro', artistName: 'Ana Ruiz', description: 'no' }, { trackName: 'El faro', artistName: 'Ana Ruiz', description: '<b>Una luz</b><br/>en &amp; el mar', artworkUrl100: ART }] }
      : { docs: [{ title: 'El faro', author_name: ['Ana Ruiz'], first_publish_year: 1990 }, { title: 'El faro', author_name: ['Ana Ruiz'], first_publish_year: 1987 }] }
    expect(await find({ title: 'El faro', authors: ['Ana Ruiz'], language: 'es' }, get)).toEqual({ description: 'Una luz\nen & el mar', year: '1987', cover: ART.replace('100x100bb', '800x1200bb'), source: 'Apple Books y Open Library' })
    expect(asked).toHaveLength(2)
    for (const u of asked) expect([...new URL(u).searchParams.keys()].every(p => ['term', 'media', 'country', 'limit', 'title', 'author', 'fields'].includes(p))).toBe(true)
  })
  test('a picture from anywhere else is not asked for', async () => {
    answer = u => u.includes('itunes') ? { results: [{ trackName: 'El faro', artistName: 'Ana Ruiz', artworkUrl100: 'https://malo.example/100x100bb.jpg' }] } : {}
    expect(await find({ title: 'El faro', authors: ['Ana Ruiz'], language: null }, get)).toBeNull()
  })
  test('an answer that is not one says nothing about the book', async () => {
    answer = () => Buffer.from('<html>')
    await expect(find({ title: 'El faro', authors: ['Ana Ruiz'], language: null }, get)).rejects.toBeInstanceOf(Busy)
  })
  test('text without its marks', () => expect(plain('<p>Uno</p><p>Dos</p>')).toBe('Uno\nDos'))
})

describe('completing', () => {
  beforeEach(async () => {
    seedBook(k.db, { id: 'a', title: 'El faro', authors: ['Ana Ruiz'] }); seedBook(k.db, { id: 'b', title: 'Nadie', authors: ['Luis Vega'] }); seedBook(k.db, { id: 'c', title: 'Sin firma' })
    const art = await picture()
    answer = u => u.includes('800x1200') ? art : !u.includes('faro') ? {} : u.includes('itunes') ? { results: [{ trackName: 'El faro', artistName: 'Ana Ruiz', description: 'Una luz', artworkUrl100: ART }] } : { docs: [{ title: 'El faro', author_name: ['Ana Ruiz'], first_publish_year: 1987 }] }
  })
  test('nothing changes until it is approved, and it can be taken back', async () => {
    const s = await look()
    expect(s).toMatchObject({ done: 2, total: 2, found: 1, waiting: 1, toAsk: 0 })
    expect(s.items).toMatchObject([{ book: { id: 'a' }, cover: true, description: 'Una luz', year: '1987' }])
    expect(row('a')).toMatchObject({ description: null, year: null, own_cover: 0 })
    expect((await jefa('GET', '/admin/finds/a/cover')).headers['content-type']).toBe('image/jpeg')
    const r = (await jefa('POST', '/admin/finds/apply', { books: [{ id: 'a' }, { id: 'nada' }] })).json()
    expect(r.done).toBe(1)
    expect(row('a')).toMatchObject({ description: 'Una luz', year: '1987', own_cover: 1 })
    expect((await finds()).waiting).toBe(0)
    await jefa('POST', `/admin/books/batch/${r.undo}/undo`)
    expect(row('a')).toMatchObject({ description: null, year: null, own_cover: 0 })
    expect((await finds()).waiting).toBe(1)
  })
  test('what is there is never written over, and what is left out does not come back', async () => {
    await look()
    await jefa('PATCH', '/admin/books/a', { description: 'La mía' })
    expect((await finds()).items[0].description).toBeUndefined()
    const r = (await jefa('POST', '/admin/finds/apply', { books: [{ id: 'a', parts: ['cover'] }] })).json()
    expect(row('a')).toMatchObject({ description: 'La mía', year: null, own_cover: 1 })
    expect((await finds()).waiting).toBe(0)
    await jefa('PATCH', '/admin/books/a', { description: 'Otra mía' })
    await jefa('POST', `/admin/books/batch/${r.undo}/undo`)
    expect(row('a')).toMatchObject({ description: 'Otra mía', own_cover: 0 })
  })
  test('said no once, it is not asked again', async () => {
    await look(); await jefa('POST', '/admin/finds/dismiss', { ids: ['a'] })
    asked = []
    expect(await look()).toMatchObject({ waiting: 0, total: 0 })
    expect(asked).toEqual([])
  })
  test('when they do not answer it stops, says so and goes on another day from there', async () => {
    const good = answer; answer = () => new Busy()
    expect(await look()).toMatchObject({ done: 0, toAsk: 2, problem: expect.stringContaining('no contestan') })
    answer = good
    const s = await look()
    expect(s).toMatchObject({ waiting: 1, toAsk: 0 }); expect(s.problem).toBeUndefined()
  })
  test('a tiny picture is not a cover', async () => {
    const good = answer, dot = await picture(20, 30); answer = u => (u.includes('800x1200') ? dot : good(u))
    expect((await look()).items[0].cover).toBeUndefined()
  })
  test('only for whoever runs the library', async () => {
    for (const [m, u] of [['GET', '/admin/finds'], ['POST', '/admin/finds/look'], ['POST', '/admin/finds/apply'], ['GET', '/admin/finds/a/cover'], ['GET', '/admin/repeated'], ['POST', '/admin/repeated/merge'], ['POST', '/admin/repeated/apart']]) expect((await k.req(m, u, k.tokens.ana)).statusCode, u).toBe(403)
  })
})

describe('repeated', () => {
  beforeEach(() => {
    seedBook(k.db, { id: 'a', title: 'El faro', authors: ['Ana Ruiz'], sizeBytes: 9000 }); seedBook(k.db, { id: 'b', title: 'El Faro', authors: ['Ana Ruiz'], sizeBytes: 100 }); seedBook(k.db, { id: 'c', title: 'Otro', authors: ['Ana Ruiz'] })
  })
  const at = (user: number, book: string) => k.db.prepare('select progress, location, finished from progress where user_id = ? and book_id = ?').get(user, book) as any
  test('keeps the read one, moves how far each was, and can be taken back', async () => {
    seedProgress(k.db, k.ids.ana, 'b', 0.5, 100); seedProgress(k.db, k.ids.luis, 'a', 0.2, 100); seedProgress(k.db, k.ids.luis, 'b', 0.9, 200); seedProgress(k.db, k.ids.jefa, 'a', 0.4, 100)
    await k.req('PUT', '/books/a/review', k.tokens.luis, { stars: 4, text: 'Bien' })
    const g = (await jefa('GET', '/admin/repeated')).json()
    expect(g).toMatchObject({ total: 1, groups: [{ best: 'a' }] })
    const r = (await jefa('POST', '/admin/repeated/merge', { groups: [{ keep: 'b', drop: ['a'] }] })).json()
    expect(row('a').missing).toBe(2)
    expect((await jefa('GET', '/admin/repeated')).json().total).toBe(0)
    expect(at(k.ids.jefa, 'b')).toEqual({ progress: 0.4, location: '', finished: 0 })
    expect(at(k.ids.luis, 'b').progress).toBe(0.9)
    expect((await k.req('GET', '/books/b/reviews', k.tokens.ana)).json()).toHaveLength(1)
    seedProgress(k.db, k.ids.jefa, 'c', 0.1, 100)
    expect((await jefa('POST', `/admin/books/batch/${r.undo}/undo`)).json().done).toBe(1)
    expect(row('a').missing).toBe(0)
    expect(at(k.ids.jefa, 'b')).toBeUndefined(); expect(at(k.ids.luis, 'b').progress).toBe(0.9); expect(at(k.ids.ana, 'b').progress).toBe(0.5)
    expect((await k.req('GET', '/books/b/reviews', k.tokens.ana)).json()).toHaveLength(0)
  })
  test('what each one marked, listed and said goes with the book, and comes back', async () => {
    const book = (id: string, title: string) => ({ id, title, authors: ['Ana Ruiz'], category: 'Novela', format: 'epub', addedAt: 5 }), A = book('a', 'El faro'), B = book('b', 'El Faro'), C = book('c', 'Otro')
    const mark = (id: string, bookId: string) => k.req('PUT', `/bookmarks/${id}`, k.tokens.ana, { id, bookId, location: '{}', label: 'x', createdAt: 1, color: 'amarillo', text: 'luz', note: '' })
    await mark('m1', 'a'); await mark('m2', 'b')
    const data = { lists: [{ id: 'l1', name: 'Mar', books: [A, C] }, { id: 'l2', name: 'Dos', books: [B, A] }], wished: [A], hidden: ['a', 'c'], opinions: { a: { stars: 4, text: '' } }, plans: { a: { until: '2027-01-01', since: '2026-01-01', from: 0, set: 1 } }, words: [], finished: [{ day: '2026-01-01', book: A }] }
    await k.req('PUT', '/own', k.tokens.ana, { base: 0, data }); await k.req('PUT', '/own', k.tokens.luis, { base: 0, data: { lists: [], wished: [C] } })
    const own = async (t: string) => (await k.req('GET', '/own', t)).json(), marks = async (b: string) => (await k.req('GET', `/books/${b}/bookmarks`, k.tokens.ana)).json().map((m: any) => m.id)
    const r = (await jefa('POST', '/admin/repeated/merge', { groups: [{ keep: 'b', drop: ['a'] }] })).json()
    expect(await marks('b')).toEqual(['m1', 'm2']); expect(await marks('a')).toEqual([])
    const now = await own(k.tokens.ana), ids = (l: any[]) => l.map(b => b.id)
    expect(now.version).toBe(2); expect(now.data.lists.map((l: any) => ids(l.books))).toEqual([['b', 'c'], ['b']]); expect(ids(now.data.wished)).toEqual(['b']); expect(now.data.wished[0].title).toBe('El Faro')
    expect(now.data.hidden).toEqual(['b', 'c']); expect(now.data.opinions).toEqual({ b: { stars: 4, text: '' } }); expect(Object.keys(now.data.plans)).toEqual(['b']); expect(now.data.finished).toEqual(data.finished)
    expect((await own(k.tokens.luis)).version).toBe(1)
    await jefa('POST', `/admin/books/batch/${r.undo}/undo`)
    expect(await marks('a')).toEqual(['m1']); expect(await own(k.tokens.ana)).toEqual({ version: 3, data })
  })
  test('taking it back leaves alone the lists that were changed since', async () => {
    const A = { id: 'a', title: 'El faro', authors: ['Ana Ruiz'], category: 'Novela', format: 'epub', addedAt: 5 }
    await k.req('PUT', '/own', k.tokens.ana, { base: 0, data: { wished: [A] } }); const r = (await jefa('POST', '/admin/repeated/merge', { groups: [{ keep: 'b', drop: ['a'] }] })).json()
    expect((await k.req('PUT', '/own', k.tokens.ana, { base: 2, data: { wished: [] } })).statusCode).toBe(200)
    await jefa('POST', `/admin/books/batch/${r.undo}/undo`); expect((await k.req('GET', '/own', k.tokens.ana)).json().data).toEqual({ wished: [] })
  })
  test('two different books are not put together, and all or none', async () => {
    expect((await jefa('POST', '/admin/repeated/merge', { groups: [{ keep: 'a', drop: ['b'] }, { keep: 'a', drop: ['c'] }] })).statusCode).toBe(409)
    expect(row('b').missing).toBe(0)
  })
  test('set apart, they are no longer repeated', async () => {
    await jefa('POST', '/admin/repeated/apart', { id: 'a' })
    expect((await jefa('GET', '/admin/repeated')).json().total).toBe(0)
    expect((await jefa('GET', '/admin/overview')).json().repeated).toBe(0)
    expect((await jefa('GET', '/admin/books?filter=repeated')).json().total).toBe(0)
  })
})

describe('series', () => {
  const add = (id: string, title: string, series: string, authors = ['Ana Ruiz']) => seedBook(k.db, { id, title, series, authors })
  const gaps = async (q = '') => (await k.req('GET', `/series/gaps${q}`, k.tokens.ana)).json()
  test('what is between those there are', async () => {
    add('1', 'La luz', 'Faros #1'); add('2', 'La sombra', 'Faros, libro 4'); add('3', 'Diario 1', 'Diario'); add('4', 'Diario 2', 'Diario'); add('5', 'Suelto', 'Isla 7')
    add('6', 'x', 'Larga 1'); add('7', 'y', 'Larga 40'); add('8', 'Dos en uno', 'Mares 1-2'); add('9', 'z', 'Mares 4')
    const g = await gaps()
    expect(g.items.map((s: any) => [s.name, s.missing])).toEqual([['Mares', [3]], ['Faros', [2, 3]]])
    expect(g.items[1]).toMatchObject({ authors: ['Ana Ruiz'], have: [1, 4], book: { id: '1' } })
    expect((await gaps('?q=faros%20ruiz')).total).toBe(1)
    add('10', 'La niebla', 'Faros 2'); add('11', 'El fin', 'Faros'); expect((await gaps()).items.map((s: any) => s.name)).toEqual(['Mares'])
  })
  test('one asked for by its number has arrived when the book does', async () => {
    add('1', 'La luz', 'Faros #1')
    await k.req('PUT', '/requests/r', k.tokens.ana, { id: 'r', kind: 'book', title: 'Faros 2', authors: ['Ana Ruiz'] })
    expect((await k.req('GET', '/requests', k.tokens.ana)).json()[0]).toMatchObject({ status: 'pending' })
    add('2', 'La sombra', 'Faros #2')
    expect((await k.req('GET', '/requests', k.tokens.ana)).json()[0]).toMatchObject({ status: 'done', bookId: '2' })
  })
})
