import { beforeEach, describe, expect, test } from 'vitest'
import { existsSync, mkdirSync, mkdtempSync, readdirSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { gunzipSync } from 'node:zlib'
import Database from 'better-sqlite3'
import sharp from 'sharp'
import { backup, openDb } from './db'
import { sortKey } from './order'
import { scanLibrary } from './scan'
import { API, makeKit, seedBook, seedProgress, type Kit } from './testkit'

let k: Kit
beforeEach(async () => { k = await makeKit() })
const jefa = (method: string, url: string, body?: unknown) => k.req(method, `/admin${url}`, k.tokens.jefa, body)
const send = (method: string, url: string, body: string | Buffer) => k.req(method, `/admin${url}`, k.tokens.jefa, Buffer.from(body as any), { 'content-type': 'application/octet-stream' })
const PDF = (n = '') => `%PDF-1.4 ${n} startxref 0 %%EOF`
const picture = (background = '#a33') => sharp({ create: { width: 600, height: 900, channels: 3, background } }).jpeg().toBuffer()
const titles = async (url: string, token = k.tokens.ana) => (await k.req('GET', url, token)).json().items.map((b: any) => b.title)

describe('the order of the books', () => {
  test('accents and opening signs do not send a title to the end', async () => {
    for (const [i, title] of ['Zorro', 'Árbol', '¿Quién?', 'éxito', 'Barco', '«Ñandú»', 'nido', '¡¿?!'].entries()) seedBook(k.db, { id: `b${i}`, title, authors: [title] })
    const sorted = ['Árbol', 'Barco', 'éxito', '«Ñandú»', 'nido', '¿Quién?', 'Zorro', '¡¿?!']
    expect(await titles('/books')).toEqual(sorted)
    expect(await titles('/books?sort=author')).toEqual(sorted)
    expect(await titles('/admin/books', k.tokens.jefa)).toEqual(sorted)
    expect((await k.req('GET', '/books', k.tokens.ana)).json().can).toEqual(['fold', 'format'])
  })
  test('the key', () => { expect(['  «Ángel»', '¿1984?', '***', 'L’été'].map(sortKey)).toEqual(['angel»', '1984?', '***', 'l’ete']) })
  test('it follows a correction, a batch, taking it back, a scan and an upload', async () => {
    const dir = join(k.booksDir, 'A', 'Uno'); mkdirSync(dir, { recursive: true }); writeFileSync(join(dir, 'b.pdf'), PDF())
    scanLibrary(k.db, k.booksDir, k.dataDir)
    const key = () => k.db.prepare('select sort_title, sort_author from books').get()
    const id = k.db.prepare('select id from books').pluck().get()
    expect(key()).toEqual({ sort_title: 'uno', sort_author: '' })
    await jefa('PATCH', `/books/${id}`, { title: '¡Último!', authors: ['Óscar'] }); expect(key()).toEqual({ sort_title: 'ultimo!', sort_author: 'oscar' })
    const { undo } = (await jefa('POST', '/books/batch', { ids: [id], authors: ['Íñigo'] })).json(); expect(key()).toMatchObject({ sort_author: 'inigo' })
    await jefa('POST', `/books/batch/${undo}/undo`); expect(key()).toMatchObject({ sort_title: 'ultimo!', sort_author: 'oscar' })
    await jefa('POST', `/books/${id}/restore`); expect(key()).toEqual({ sort_title: 'uno', sort_author: '' })
    const sent = (await send('POST', '/books?name=%C3%89pica.pdf', PDF())).json().book.id
    expect(k.db.prepare('select sort_title from books where id = ?').pluck().get(sent)).toBe('epica')
  })
  test('only epub, or only PDF', async () => {
    seedBook(k.db, { id: 'a', title: 'A' }); seedBook(k.db, { id: 'b', title: 'B', format: 'pdf' })
    expect(await titles('/books?format=pdf')).toEqual(['B']); expect(await titles('/books?format=epub')).toEqual(['A']); expect(await titles('/books?format=otro')).toEqual(['A', 'B'])
  })
  test('a database from the version before is put in order, and so is what that version writes later', () => {
    const file = join(mkdtempSync(join(tmpdir(), 'leer-')), 'db.sqlite'); openDb(file).close()
    const raw = new Database(file)
    raw.prepare("insert into books(id, path, category, title, authors, author_sort, format, size_bytes, added_at) values ('a','a','A','¿Árbol?','[]','','epub',1,1)").run(); raw.close()
    const db = openDb(file)
    expect(db.prepare('select sort_title from books').pluck().get()).toBe('arbol?')
  })
})

describe('answers', () => {
  beforeEach(() => { for (let i = 0; i < 30; i++) seedBook(k.db, { id: `b${i}`, title: `Libro ${i}` }) })
  test('long ones are squeezed only for whoever can open them', async () => {
    const plain = await k.req('GET', '/books', k.tokens.ana), small = await k.req('GET', '/books', k.tokens.ana, undefined, { 'accept-encoding': 'gzip, deflate, br' })
    expect(plain.headers['content-encoding']).toBeUndefined()
    expect(small.headers['content-encoding']).toBe('gzip'); expect(small.headers.vary).toContain('Accept-Encoding')
    expect(JSON.parse(gunzipSync(small.rawPayload).toString())).toEqual(plain.json())
    expect(small.rawPayload.length).toBeLessThan(plain.rawPayload.length / 3)
    expect((await k.req('GET', '/books', k.tokens.ana, undefined, { 'accept-encoding': 'gzip;q=0' })).headers['content-encoding']).toBeUndefined()
    expect((await k.req('GET', '/me', k.tokens.ana, undefined, { 'accept-encoding': 'gzip' })).headers['content-encoding']).toBeUndefined()
  })
  test('what has not changed is not sent again, and what is of one person is not for another', async () => {
    const a = await k.req('GET', '/books', k.tokens.ana), tag = { 'if-none-match': a.headers.etag as string }
    const same = await k.req('GET', '/books', k.tokens.ana, undefined, tag)
    expect(same.statusCode).toBe(304); expect(same.rawPayload.length).toBe(0)
    seedProgress(k.db, k.ids.ana, 'b1', 0.5, 5)
    expect((await k.req('GET', '/books', k.tokens.ana, undefined, tag)).statusCode).toBe(200)
    expect((await k.req('GET', '/books', undefined, undefined, tag)).statusCode).toBe(401)
    expect(a.headers['cache-control']).toBe('private, no-cache')
  })
})

describe('what is one’s own', () => {
  test('it is not sent to whoever has it already', async () => {
    const get = async (q = '') => (await k.req('GET', `/own${q}`, k.tokens.ana)).json()
    expect(await get('?have=0')).toEqual({ version: 0, data: null })
    await k.req('PUT', '/own', k.tokens.ana, { base: 0, data: { a: 'ñ' } })
    expect(await get('?have=1')).toEqual({ version: 1, data: null })
    for (const q of ['', '?have=0', '?have=2', '?have=x', '?have=']) expect(await get(q), q).toEqual({ version: 1, data: { a: 'ñ' } })
  })
  test('one of eight megas is kept, and one too big says so', async () => {
    expect((await k.req('PUT', '/own', k.tokens.ana, { base: 0, data: { a: 'x'.repeat(8 << 20) } })).statusCode).toBe(200)
    const no = await k.req('PUT', '/own', k.tokens.ana, { base: 1, data: { a: 'x'.repeat(17 << 20) } })
    expect(no.statusCode).toBe(413); expect(no.json().message).toBe('Tus listas y opiniones ocupan demasiado')
    expect((await k.req('PUT', '/own', k.tokens.ana, { base: 0, data: {} })).json()).toMatchObject({ version: 1 })
  })
})

describe('leaving a book as it was', () => {
  test('also when only its cover was changed', async () => {
    const dir = join(k.booksDir, 'A', 'Uno'); mkdirSync(dir, { recursive: true }); writeFileSync(join(dir, 'b.pdf'), PDF()); writeFileSync(join(dir, 'cover.jpg'), await picture('#fff'))
    scanLibrary(k.db, k.booksDir, k.dataDir)
    const id = k.db.prepare('select id from books').pluck().get(), cover = async () => (await k.req('GET', `/books/${id}/cover`, k.tokens.ana)).rawPayload
    const was = await cover()
    const b = (await send('PUT', `/books/${id}/cover`, await picture('#000'))).json()
    expect(b.edited).toBe(true); expect((await jefa('GET', '/books?filter=edited')).json().total).toBe(1); expect((await jefa('GET', '/overview')).json().edited).toBe(1)
    expect((await cover()).equals(was)).toBe(false)
    const after = (await jefa('POST', `/books/${id}/restore`)).json()
    expect(after.edited).toBe(false); expect(after.coverV).toBeGreaterThan(b.coverV); expect((await cover()).equals(was)).toBe(true)
  })
  test('one that was sent and given another file can still be opened', async () => {
    const id = (await send('POST', '/books?name=Uno.pdf', PDF('primero'))).json().book.id
    await jefa('PATCH', `/books/${id}`, { title: 'Otro', hidden: false })
    await send('PUT', `/books/${id}/file`, PDF('segundo'))
    expect((await jefa('POST', `/books/${id}/restore`)).json().title).toBe('Uno')
    await jefa('PATCH', `/books/${id}`, { hidden: false })
    const f = await k.req('GET', `/books/${id}/file`, k.tokens.ana)
    expect(f.statusCode).toBe(200); expect(f.body).toContain('segundo')
  })
})

describe('at the same time', () => {
  test('two copies asked for at once are one', async () => {
    const dir = join(k.dataDir, 'c'), [a, b] = await Promise.all([backup(k.db, dir), backup(k.db, dir)])
    expect(a).toBe(b); expect(readdirSync(dir)).toEqual([a])
  })
  test('two files for one book: one stays and none is left over', async () => {
    const id = (await send('POST', '/books?name=Uno.pdf', PDF())).json().book.id
    const all = await Promise.all([1, 2, 3].map(n => send('PUT', `/books/${id}/file`, PDF(String(n)))))
    expect(all.map(r => r.statusCode)).toEqual([200, 200, 200])
    expect(readdirSync(join(k.dataDir, 'libros')).length).toBe(1)
    expect((await k.req('GET', `/books/${id}/file`, k.tokens.jefa)).statusCode).toBe(200)
  })
  test('a password changed while someone comes in with the old one', async () => {
    const [old] = await Promise.all([
      k.app.inject({ method: 'POST', url: `${API}/auth/login`, payload: { username: 'ana', password: 'clave-de-ana' } }),
      (async () => { k.db.prepare("update users set pass_hash = 'otra' where username = 'ana'").run() })(),
      new Promise<void>(r => setImmediate(() => { k.db.prepare("update users set pass_hash = 'otra' where username = 'ana'").run(); r() })),
    ])
    expect(old.statusCode).toBe(401)
  })
})

test('a full disk is told as what it is', async () => {
  const { buildApp } = await import('./app'), app = buildApp({ db: k.db, booksDir: k.booksDir, dataDir: k.dataDir })
  app.get('/lleno', async () => { throw Object.assign(new Error('disk'), { code: 'SQLITE_FULL' }) })
  const r = await app.inject('/lleno')
  expect(r.statusCode).toBe(507); expect(r.json().message).toBe('No queda espacio en el servidor')
})
test('a request finds its book also among many with those words', async () => {
  for (let i = 0; i < 260; i++) seedBook(k.db, { id: `m${i}`, title: `Mar ${i}`, authors: ['Ana Gil'] })
  seedBook(k.db, { id: 'este', title: 'Mar', authors: ['Ana Gil'] })
  await k.req('PUT', '/requests/q', k.tokens.ana, { id: 'q', kind: 'book', title: 'Mar', authors: ['Ana Gil'] })
  expect((await k.req('GET', '/requests', k.tokens.ana)).json()[0]).toMatchObject({ status: 'done', bookId: 'este' })
})
test('strange words to look for do not break anything', async () => {
  seedBook(k.db, { id: 'a', title: 'Uno' })
  for (const q of ['"', '*', 'a"b', 'NEAR(', 'ª', 'º½', '\u0301', 'NOT', '-uno', 'a OR', '漢字', '\u0000', '😀', 'ß'.repeat(500), 'x:y', "';--"])
    for (const [u, t] of [['/books', k.tokens.ana], ['/admin/books', k.tokens.jefa]]) expect((await k.req('GET', `${u}?q=${encodeURIComponent(q)}&page=-1&sort=__proto__`, t)).statusCode, q).toBe(200)
})
test('names that try to get out of the folder', async () => {
  for (const id of ['..%2f..%2fleer.sqlite', '%2e%2e', '@libros%2fx', 'a%00b']) for (const p of ['cover', 'file']) expect((await k.req('GET', `/books/${id}/${p}`, k.tokens.jefa)).statusCode).toBe(404)
  const b = (await send('POST', `/books?name=${encodeURIComponent('../../../fuera.pdf')}`, PDF())).json().book
  expect(b.title).toBe('fuera'); expect(existsSync(join(k.dataDir, '..', 'fuera.pdf'))).toBe(false)
})
test('looking at the invitation many times does not leave one without inviting', async () => {
  const codes: string[] = []
  for (let i = 0; i < 45; i++) { const r = await k.req('POST', '/admin/invites', k.tokens.jefa); expect(r.statusCode).toBe(200); codes.push(r.json().code) }
  const use = (code: string) => k.app.inject({ method: 'POST', url: `${API}/auth/code`, payload: { code } })
  expect((await use(codes[44])).statusCode).toBe(200); expect((await use(codes[5])).statusCode).toBe(200); expect((await use(codes[0])).statusCode).toBe(401)
})
