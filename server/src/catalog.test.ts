import { beforeEach, describe, expect, test } from 'vitest'
import { existsSync, mkdirSync, readdirSync, writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import sharp from 'sharp'
import { makeKit, seedBook, seedProgress, type Kit } from './testkit'

let k: Kit
beforeEach(async () => { k = await makeKit() })

const list = async (qs: string, who: keyof Kit['tokens'] = 'ana') => (await k.req('GET', `/books${qs}`, k.tokens[who])).json()
const titles = async (qs: string, who: keyof Kit['tokens'] = 'ana') => (await list(qs, who)).items.map((b: any) => b.title)

function seedThree() {
  seedBook(k.db, { id: 'a', title: 'Zorro', authors: ['Isabel Allende'], authorSort: 'Allende, Isabel', category: 'Aventura', addedAt: 300 })
  seedBook(k.db, { id: 'b', title: 'Don Quijóte', authors: ['Miguel de Cervantes'], authorSort: 'Cervantes, Miguel de', category: 'Clásicos', series: 'Caballerías', addedAt: 100 })
  seedBook(k.db, { id: 'c', title: 'Aleph', authors: ['Jorge Luis Borges'], authorSort: 'Borges, Jorge Luis', category: 'Clásicos', addedAt: 200, format: 'pdf' })
}

describe('GET /books', () => {
  test('requires a session', async () => {
    expect((await k.req('GET', '/books')).statusCode).toBe(401)
  })

  test('pages by 60 without repeating and reports the total', async () => {
    for (let i = 0; i < 130; i++) seedBook(k.db, { id: `n${i}`, title: `Libro ${String(i).padStart(3, '0')}` })
    const p0 = await list('?page=0')
    const p1 = await list('?page=1')
    const p2 = await list('?page=2')
    expect(p0.total).toBe(130)
    expect([p0.items.length, p1.items.length, p2.items.length]).toEqual([60, 60, 10])
    expect(p1.page).toBe(1)
    const ids = new Set([...p0.items, ...p1.items, ...p2.items].map((b: any) => b.id))
    expect(ids.size).toBe(130)
  })

  test('sorts by title, author surname and newest first', async () => {
    seedThree()
    expect(await titles('?sort=title')).toEqual(['Aleph', 'Don Quijóte', 'Zorro'])
    expect(await titles('?sort=author')).toEqual(['Zorro', 'Aleph', 'Don Quijóte'])
    expect(await titles('?sort=added')).toEqual(['Zorro', 'Aleph', 'Don Quijóte'])
  })

  test('returns the summary shape with the asker\'s own progress', async () => {
    seedThree()
    seedProgress(k.db, k.ids.ana, 'b', 0.42, 5000)
    const b = (await list('?q=quijote')).items[0]
    expect(b).toEqual({
      id: 'b', title: 'Don Quijóte', authors: ['Miguel de Cervantes'], category: 'Clásicos', series: 'Caballerías',
      format: 'epub', addedAt: 100, progress: 0.42, finished: false, readAt: 5000,
    })
    const other = (await list('?q=quijote', 'luis')).items[0]
    expect(other.progress).toBeUndefined()
  })

  test('filters by reading status per user', async () => {
    seedThree()
    seedProgress(k.db, k.ids.ana, 'a', 0.3, 5000)
    seedProgress(k.db, k.ids.ana, 'b', 1, 6000, true)
    seedProgress(k.db, k.ids.luis, 'c', 0.5, 7000)
    expect(await titles('?status=in-progress')).toEqual(['Zorro'])
    expect(await titles('?status=finished')).toEqual(['Don Quijóte'])
    expect(await titles('?status=not-started')).toEqual(['Aleph'])
    expect(await titles('?status=in-progress', 'luis')).toEqual(['Aleph'])
    expect((await list('?status=all')).total).toBe(3)
  })

  test('filters by category, author and series', async () => {
    seedThree()
    expect(await titles('?category=Cl%C3%A1sicos')).toEqual(['Aleph', 'Don Quijóte'])
    expect(await titles('?author=Jorge%20Luis%20Borges')).toEqual(['Aleph'])
    expect(await titles('?series=Caballer%C3%ADas')).toEqual(['Don Quijóte'])
  })

  test('searches by prefix, without accents, in title and author', async () => {
    seedThree()
    expect(await titles('?q=quij')).toEqual(['Don Quijóte'])
    expect(await titles('?q=BORGES')).toEqual(['Aleph'])
    expect(await titles('?q=don%20cerv')).toEqual(['Don Quijóte'])
    expect(await titles('?q=nadaquever')).toEqual([])
  })

  test('search text full of query operators is harmless', async () => {
    seedThree()
    for (const q of ['"*) OR', 'a AND (', '-', '"', 'title:x NEAR(', '   ']) {
      const res = await k.req('GET', `/books?q=${encodeURIComponent(q)}`, k.tokens.ana)
      expect(res.statusCode).toBe(200)
    }
    expect((await list(`?q=${encodeURIComponent('   ')}`)).total).toBe(3)
  })

  test('never lists books that are gone from disk', async () => {
    seedThree()
    seedBook(k.db, { id: 'x', title: 'Fantasma', missing: 1 })
    expect((await list('')).total).toBe(3)
    expect(await titles('?q=fantasma')).toEqual([])
  })

  test('books in progress say when they were last read', async () => {
    seedThree()
    seedProgress(k.db, k.ids.ana, 'a', 0.3, 5000)
    const res = await k.req('GET', '/books?status=in-progress', k.tokens.ana)
    expect(res.json().items.map((b: any) => [b.id, b.readAt])).toEqual([['a', 5000]])
  })

  test('bad parameters fall back instead of failing', async () => {
    seedThree()
    const res = await k.req('GET', '/books?page=-3&sort=nope&status=nope', k.tokens.ana)
    expect(res.statusCode).toBe(200)
    expect(res.json().page).toBe(0)
  })
})

test('GET /categories counts visible books per category', async () => {
  seedThree()
  seedBook(k.db, { id: 'x', title: 'Fantasma', category: 'Aventura', missing: 1 })
  const res = await k.req('GET', '/categories', k.tokens.ana)
  expect(res.json()).toEqual([{ name: 'Aventura', count: 1 }, { name: 'Clásicos', count: 2 }])
})

describe('GET /home', () => {
  test('continue reading is the user\'s unfinished books, most recent first', async () => {
    seedThree()
    seedProgress(k.db, k.ids.ana, 'a', 0.3, 5000)
    seedProgress(k.db, k.ids.ana, 'c', 0.1, 9000)
    seedProgress(k.db, k.ids.ana, 'b', 1, 9500, true)
    seedProgress(k.db, k.ids.luis, 'b', 0.2, 9900)
    const home = (await k.req('GET', '/home', k.tokens.ana)).json()
    expect(home.continueReading.map((b: any) => b.title)).toEqual(['Aleph', 'Zorro'])
    expect(home.continueReading[0].progress).toBe(0.1)
    expect(home.continueReading.map((b: any) => b.readAt)).toEqual([9000, 5000])
    expect(home.recentlyAdded.find((b: any) => b.title === 'Don Quijóte').readAt).toBe(9500) // his own, not Luis's
    expect(home.recentlyAdded.map((b: any) => b.title)).toEqual(['Zorro', 'Aleph', 'Don Quijóte'])
  })

  test('caps continue reading at 10 and recently added at 20', async () => {
    for (let i = 0; i < 25; i++) {
      seedBook(k.db, { id: `n${i}`, title: `L${i}`, addedAt: i })
      seedProgress(k.db, k.ids.ana, `n${i}`, 0.5, 1000 + i)
    }
    const home = (await k.req('GET', '/home', k.tokens.ana)).json()
    expect(home.continueReading).toHaveLength(10)
    expect(home.recentlyAdded).toHaveLength(20)
  })
})

describe('one book', () => {
  test('detail includes size and description; unknown and missing are 404', async () => {
    seedThree()
    seedBook(k.db, { id: 'x', title: 'Fantasma', missing: 1 })
    const res = await k.req('GET', '/books/b', k.tokens.ana)
    expect(res.json()).toMatchObject({ id: 'b', title: 'Don Quijóte', sizeBytes: 1000, language: 'es' })
    expect((await k.req('GET', '/books/nope', k.tokens.ana)).statusCode).toBe(404)
    expect((await k.req('GET', '/books/x', k.tokens.ana)).statusCode).toBe(404)
  })

  function putFile(rel: string, content: Buffer) {
    const p = join(k.booksDir, rel)
    mkdirSync(dirname(p), { recursive: true })
    writeFileSync(p, content)
  }

  test('the file is served whole and by range', async () => {
    const data = Buffer.from(Array.from({ length: 1000 }, (_, i) => i % 251))
    seedBook(k.db, { id: 'f', title: 'Con archivo', path: 'Cat/F/f.epub', sizeBytes: 1000 })
    putFile('Cat/F/f.epub', data)
    const whole = await k.req('GET', '/books/f/file', k.tokens.ana)
    expect(whole.statusCode).toBe(200)
    expect(whole.headers['content-length']).toBe('1000')
    expect(whole.headers['content-type']).toBe('application/epub+zip')
    expect(whole.rawPayload.equals(data)).toBe(true)
    const part = await k.req('GET', '/books/f/file', k.tokens.ana, undefined, { range: 'bytes=0-99' })
    expect(part.statusCode).toBe(206)
    expect(part.rawPayload.length).toBe(100)
    expect(part.headers['content-range']).toBe('bytes 0-99/1000')
    expect(part.rawPayload.equals(data.subarray(0, 100))).toBe(true)
  })

  test('a book whose file vanished answers 404, not 500', async () => {
    seedBook(k.db, { id: 'g', title: 'Sin archivo', path: 'Cat/G/g.epub' })
    expect((await k.req('GET', '/books/g/file', k.tokens.ana)).statusCode).toBe(404)
  })

  test('the file and cover need a session', async () => {
    seedBook(k.db, { id: 'f', title: 'Con archivo', path: 'Cat/F/f.epub' })
    expect((await k.req('GET', '/books/f/file')).statusCode).toBe(401)
    expect((await k.req('GET', '/books/f/cover')).statusCode).toBe(401)
  })

  test('the cover is resized once and then served from the cache', async () => {
    const big = await sharp({ create: { width: 1200, height: 1800, channels: 3, background: '#884422' } }).jpeg().toBuffer()
    seedBook(k.db, { id: 'h', title: 'Con portada', path: 'Cat/H/h.epub', hasCover: 1 })
    putFile('Cat/H/h.epub', Buffer.from('x'))
    putFile('Cat/H/cover.jpg', big)
    const first = await k.req('GET', '/books/h/cover?w=240', k.tokens.ana)
    expect(first.statusCode).toBe(200)
    expect(first.headers['content-type']).toBe('image/jpeg')
    const meta = await sharp(first.rawPayload).metadata()
    expect(meta.width).toBe(240)
    expect(first.rawPayload.length).toBeLessThan(big.length)
    const cached = readdirSync(join(k.dataDir, 'thumbs'))
    expect(cached).toEqual(['h-240.jpg'])
    writeFileSync(join(k.booksDir, 'Cat/H/cover.jpg'), 'ya no es una imagen')
    const second = await k.req('GET', '/books/h/cover?w=240', k.tokens.ana)
    expect(second.statusCode).toBe(200)
    expect(second.rawPayload.equals(first.rawPayload)).toBe(true)
  })

  test('an unsupported width falls back to 240; no cover or a broken cover is 404', async () => {
    const img = await sharp({ create: { width: 600, height: 900, channels: 3, background: '#224488' } }).jpeg().toBuffer()
    seedBook(k.db, { id: 'h', title: 'Con portada', path: 'Cat/H/h.epub', hasCover: 1 })
    putFile('Cat/H/cover.jpg', img)
    const res = await k.req('GET', '/books/h/cover?w=99999', k.tokens.ana)
    expect((await sharp(res.rawPayload).metadata()).width).toBe(240)
    seedBook(k.db, { id: 'i', title: 'Sin portada', path: 'Cat/I/i.epub', hasCover: 0 })
    expect((await k.req('GET', '/books/i/cover', k.tokens.ana)).statusCode).toBe(404)
    seedBook(k.db, { id: 'j', title: 'Portada rota', path: 'Cat/J/j.epub', hasCover: 1 })
    putFile('Cat/J/cover.jpg', Buffer.from('no es imagen'))
    expect((await k.req('GET', '/books/j/cover', k.tokens.ana)).statusCode).toBe(404)
    expect(existsSync(join(k.dataDir, 'thumbs', 'j-240.jpg'))).toBe(false)
  })
})
