import { beforeEach, describe, expect, it, test } from 'vitest'
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import sharp from 'sharp'
import { buildApp } from './app'
import { backups, openDb } from './db'
import { scanLibrary, scanSoon } from './scan'
import { API, makeKit, seedBook, seedProgress, type Kit } from './testkit'

let k: Kit
beforeEach(async () => { k = await makeKit() })
const jefa = (method: string, url: string, body?: unknown) => k.req(method, `/admin${url}`, k.tokens.jefa, body)
const login = (username: string, password: string, headers: Record<string, string> = {}) => k.app.inject({ method: 'POST', url: `${API}/auth/login`, payload: { username, password }, headers })
const PDF = '%PDF-1.4 … startxref 0 %%EOF'
const sendFile = (method: string, url: string, body: string | Buffer) => k.req(method, url, k.tokens.jefa, Buffer.from(body as any), { 'content-type': 'application/octet-stream' })
function folder(category: string, name: string, files: Record<string, string | Buffer> = { 'b.pdf': PDF }) {
  const p = join(k.booksDir, category, name)
  mkdirSync(p, { recursive: true })
  for (const [n, c] of Object.entries(files)) writeFileSync(join(p, n), c)
  return p
}
const only = () => k.db.prepare('select * from books').get() as any
const picture = () => sharp({ create: { width: 600, height: 900, channels: 3, background: '#a33' } }).jpeg().toBuffer()

test('no route is left without its guard', async () => {
  const routes: { method: string; url: string }[] = []
  const app = buildApp({ db: k.db, booksDir: k.booksDir, dataDir: k.dataDir })
  app.addHook('onRoute', r => { for (const m of [r.method].flat()) if (m !== 'HEAD' && m !== 'OPTIONS') routes.push({ method: m, url: r.url }) })
  await app.ready()
  const open = [`${API}/health`, `${API}/auth/login`, `${API}/auth/code`, '/leer/leer.apk']
  const guarded = routes.filter(r => !open.includes(r.url) && !r.url.includes('*'))
  expect(guarded.length).toBeGreaterThan(40)
  for (const r of guarded) {
    const url = r.url.replace(/:\w+/g, '1'), payload = r.method === 'GET' ? undefined : {}
    expect((await app.inject({ method: r.method as any, url, payload })).statusCode, `${r.method} ${r.url}`).toBe(401)
    if (url.includes('/admin/')) expect((await app.inject({ method: r.method as any, url, payload, headers: { authorization: `Bearer ${k.tokens.ana}` } })).statusCode, `${r.method} ${r.url}`).toBe(403)
  }
})

describe('guessing passwords', () => {
  test('many guesses at the same time count like one after another', async () => {
    const all = await Promise.all(Array.from({ length: 12 }, (_, i) => login('ana', i === 11 ? 'clave-de-ana' : `mala-${i}`)))
    expect(all.filter(r => r.statusCode === 429).length).toBe(7)
    expect(all[11].statusCode).toBe(429)
  })
  test('an address made up by whoever calls does not count as another one', async () => {
    for (let i = 0; i < 5; i++) await login('ana', 'mala', { 'x-forwarded-for': `9.9.9.${i}, 1.2.3.4` })
    expect((await login('ana', 'mala', { 'x-forwarded-for': '9.9.9.9, 1.2.3.4' })).statusCode).toBe(429)
  })
  test('one address cannot go through everybody', async () => {
    const all: number[] = []
    for (let i = 0; i < 10; i++) all.push(...(await Promise.all(Array.from({ length: 4 }, (_, n) => login(`gente${i}-${n}`, 'mala')))).map(r => r.statusCode))
    expect(all.every(s => s === 401)).toBe(true)
    expect((await login('ana', 'clave-de-ana')).statusCode).toBe(429)
    expect((await login('ana', 'clave-de-ana', { 'x-forwarded-for': '5.5.5.5' })).statusCode).toBe(200)
  }, 40_000)
  test('a good one does not use up the tries', async () => {
    for (let i = 0; i < 8; i++) expect((await login('ana', 'clave-de-ana')).statusCode).toBe(200)
  })
  test('nor can the password be guessed from an open session', async () => {
    for (let i = 0; i < 5; i++) expect((await k.req('POST', '/me/password', k.tokens.ana, { current: `mala-${i}`, next: 'otra-clave-1' })).statusCode).toBe(400)
    expect((await k.req('POST', '/me/password', k.tokens.ana, { current: 'clave-de-ana', next: 'otra-clave-1' })).statusCode).toBe(429)
  })
})

test('the same new name twice at once is a refusal, not a failure', async () => {
  const make = () => jefa('POST', '/users', { username: 'nuria', password: 'larga-larga', role: 'user' })
  expect((await Promise.all([make(), make()])).map(r => r.statusCode).sort()).toEqual([200, 409])
})

test('odd questions about the books do not break anything', async () => {
  seedBook(k.db, { id: 'b1', title: 'Uno' })
  for (const q of ['page=1e300', 'page=99999999999999999', 'q=a&q=b', 'category=a&category=b', 'author=a&author=b', 'series=a&series=b', 'sort=a&sort=b'])
    for (const u of ['/books', '/admin/books']) expect((await k.req('GET', `${u}?${q}`, k.tokens.jefa)).statusCode, u + q).toBe(200)
})

describe('the library\'s folder', () => {
  test('an empty folder is one that is not there: no book is given up', () => {
    folder('A', 'Uno')
    scanLibrary(k.db, k.booksDir, k.dataDir)
    rmSync(join(k.booksDir, 'A'), { recursive: true })
    expect(scanLibrary(k.db, k.booksDir, k.dataDir)).toEqual({ added: 0, updated: 0, missing: 0 })
    expect(only().missing).toBe(0)
  })
  test('looking through it lets the others through', async () => {
    for (let i = 0; i < 300; i++) folder('A', `Libro ${i}`)
    let turns = 0
    const tick = () => { turns++; timer = setImmediate(tick) }
    let timer = setImmediate(tick)
    const [a, b] = await Promise.all([scanSoon(k.db, k.booksDir, k.dataDir), scanSoon(k.db, k.booksDir, k.dataDir)])
    clearImmediate(timer)
    expect(a).toEqual({ added: 300, updated: 0, missing: 0 })
    expect(b).toEqual(a) // the one already going on
    expect(turns).toBeGreaterThan(20)
  })
  test('a book whose folder went, given a new file, stays', async () => {
    const p = folder('A', 'Uno'); folder('A', 'Dos')
    scanLibrary(k.db, k.booksDir, k.dataDir)
    const id = k.db.prepare("select id from books where title = 'Uno'").pluck().get() as string
    rmSync(p, { recursive: true })
    scanLibrary(k.db, k.booksDir, k.dataDir)
    expect((await sendFile('PUT', `/admin/books/${id}/file`, PDF + ' nuevo')).json().state).toBe('visible')
    scanLibrary(k.db, k.booksDir, k.dataDir)
    expect((await jefa('GET', `/books/${id}`)).json().state).toBe('visible')
    expect((await k.req('GET', `/books/${id}/file`, k.tokens.ana)).statusCode).toBe(200)
  })
  test('with another file, a book keeps the cover of its folder', async () => {
    folder('A', 'Uno', { 'b.pdf': PDF, 'cover.jpg': await picture() })
    scanLibrary(k.db, k.booksDir, k.dataDir)
    const id = only().id
    await sendFile('PUT', `/admin/books/${id}/file`, PDF + ' nuevo')
    expect((await k.req('GET', `/books/${id}/cover?w=480`, k.tokens.ana)).statusCode).toBe(200)
  })
  test('edited, it is still found by the words of its folder', async () => {
    folder('A', 'Bruma (Costa 2) Ana Ruiz', { 'b.pdf': PDF, 'metadata.json': JSON.stringify({ title: 'Un título de anuncio', authors: ['Ruiz, Ana'] }) })
    scanLibrary(k.db, k.booksDir, k.dataDir)
    const found = async () => (await k.req('GET', '/books?q=anuncio', k.tokens.ana)).json().total
    expect(await found()).toBe(1)
    await jefa('PATCH', `/books/${only().id}`, { category: 'Otra' })
    expect(await found()).toBe(1)
    await jefa('POST', `/books/${only().id}/restore`)
    expect(await found()).toBe(1)
  })
  test('left as it was, one without a cover is without a cover again', async () => {
    folder('A', 'Uno'); scanLibrary(k.db, k.booksDir, k.dataDir)
    const id = only().id, without = async () => (await jefa('GET', '/books?filter=nocover')).json().total
    expect(await without()).toBe(1)
    expect((await sendFile('PUT', `/admin/books/${id}/cover`, await picture())).statusCode).toBe(200)
    expect(await without()).toBe(0)
    await jefa('PATCH', `/books/${id}`, { year: '1999' })
    await jefa('POST', `/books/${id}/restore`)
    expect(await without()).toBe(1)
    expect((await jefa('GET', '/overview')).json().noCover).toBe(1)
  })
})

test('a book put away is not recommended any more', async () => {
  seedBook(k.db, { id: 'b1', title: 'Uno' })
  await k.req('PUT', '/recommendations/r1', k.tokens.luis, { id: 'r1', to: k.ids.ana, bookId: 'b1' })
  const got = async () => (await k.req('GET', '/recommendations', k.tokens.ana)).json().length
  expect(await got()).toBe(1)
  await jefa('PATCH', '/books/b1', { hidden: true })
  expect(await got()).toBe(0)
})

test('what an upload cut short left behind is cleared away', async () => {
  mkdirSync(join(k.dataDir, 'llegando'), { recursive: true })
  writeFileSync(join(k.dataDir, 'llegando', 'medio'), 'x')
  await buildApp({ db: k.db, booksDir: k.booksDir, dataDir: k.dataDir }).ready()
  expect(existsSync(join(k.dataDir, 'llegando', 'medio'))).toBe(false)
})

test('a copy that fails leaves the one there was', async () => {
  const dir = join(k.dataDir, 'backups'), name = (await jefa('POST', '/backup')).json().name
  const before = readFileSync(join(dir, name))
  mkdirSync(join(dir, `${name}.${process.pid}.nueva`)) // in the way
  expect((await jefa('POST', '/backup')).statusCode).toBe(500)
  expect(readFileSync(join(dir, name)).equals(before)).toBe(true)
  expect(backups(dir)).toEqual([name])
})

describe('downloading in parts', () => {
  beforeEach(() => { folder('A', 'Uno'); scanLibrary(k.db, k.booksDir, k.dataDir) })
  const get = (headers = {}) => k.req('GET', `/books/${only().id}/file`, k.tokens.ana, undefined, headers)
  it('says which file it is, and does not send it again', async () => {
    const tag = (await get()).headers.etag as string
    expect(tag).toMatch(/^"[\w-]+"$/)
    const again = await get({ 'if-none-match': tag })
    expect(again.statusCode).toBe(304); expect(again.body).toBe('')
    expect((await get({ 'if-none-match': '"otro"' })).statusCode).toBe(200)
  })
  it('goes on from where it was only if it is the same file', async () => {
    const tag = (await get()).headers.etag as string, rest = await get({ range: 'bytes=5-', 'if-range': tag })
    expect(rest.statusCode).toBe(206); expect(rest.body).toBe(Buffer.from(PDF).subarray(5).toString())
    writeFileSync(join(k.booksDir, 'A', 'Uno', 'b.pdf'), PDF + ' cambiado')
    const whole = await get({ range: 'bytes=5-', 'if-range': tag })
    expect(whole.statusCode).toBe(200); expect(whole.body).toBe(PDF + ' cambiado')
    expect(whole.headers.etag).not.toBe(tag)
  })
})

describe('the panel', () => {
  beforeEach(() => {
    seedBook(k.db, { id: 'b1', title: 'Uno', authors: ['Ana Ruiz'], category: 'Novela', addedAt: 1, sizeBytes: 10 })
    seedBook(k.db, { id: 'b2', title: 'Dos', authors: ['Ana Ruiz'], category: 'Ensayo', addedAt: 3, sizeBytes: 30 })
    seedBook(k.db, { id: 'b3', title: 'Tres', category: 'Novela', addedAt: 2, sizeBytes: 20, format: 'pdf' })
    k.db.prepare("update books set description = 'x' where id = 'b1'").run()
    seedProgress(k.db, k.ids.ana, 'b3', 0.5, 1); seedProgress(k.db, k.ids.luis, 'b3', 0.5, 1); seedProgress(k.db, k.ids.ana, 'b1', 0.5, 1)
  })
  const ids = async (q: string) => { const r = (await jefa('GET', `/books?${q}`)).json(); return [r.items.map((b: any) => b.id).join(' '), r.filter] }
  it('filters by category and by what is missing, and sorts', async () => {
    expect(await ids('category=Novela')).toEqual(['b3 b1', 'all'])
    expect(await ids('filter=noabout')).toEqual(['b2 b3', 'noabout'])
    expect(await ids('filter=unread')).toEqual(['b2', 'unread'])
    expect(await ids('filter=que-no-hay')).toEqual(['b2 b3 b1', 'all'])
    expect(await ids('sort=added')).toEqual(['b2 b3 b1', 'all'])
    expect(await ids('sort=readers')).toEqual(['b3 b1 b2', 'all'])
    expect(await ids('sort=size')).toEqual(['b2 b3 b1', 'all'])
    expect(await ids('q=ruiz&category=Ensayo')).toEqual(['b2', 'all'])
  })
  it('counts what is worth looking at', async () => {
    await k.req('POST', '/sessions', k.tokens.ana, [{ id: 's1', bookId: 'b1', day: new Date().toISOString().slice(0, 10), startedAt: Date.now() - 700_000, endedAt: Date.now(), seconds: 600, progressFrom: 0, progressTo: 0.1 }])
    const o = (await jefa('GET', '/overview')).json()
    expect(o).toMatchObject({ noAuthor: 1, noAbout: 2, noYear: 3, noCategory: 0, repeated: 0, unread: 1 })
    expect(o.days).toEqual([{ day: new Date().toISOString().slice(0, 10), seconds: 600, readers: 1, books: 1 }])
  })
  it('changes several books at once, all or none', async () => {
    const r = await jefa('POST', '/books/batch', { ids: ['b1', 'b2', 'b1'], category: 'Cuentos', authors: ['Marcos Olmo'] })
    expect(r.json()).toEqual({ done: 2, undo: expect.any(Number) })
    expect(await ids('category=Cuentos')).toEqual(['b2 b1', 'all'])
    expect((await k.req('GET', '/books?q=olmo', k.tokens.ana)).json().total).toBe(2)
    expect((await jefa('POST', '/books/batch', { ids: ['b3', 'nada'], hidden: true })).statusCode).toBe(404)
    expect((await k.req('GET', '/books', k.tokens.ana)).json().total).toBe(3)
    await jefa('POST', '/books/batch', { ids: ['b1', 'b3'], hidden: true })
    expect((await k.req('GET', '/books', k.tokens.ana)).json().total).toBe(1)
    // Each can still be left as it was.
    expect((await jefa('POST', '/books/b1/restore')).json()).toMatchObject({ category: 'Novela', authors: ['Ana Ruiz'], state: 'visible' })
    for (const bad of [{ ids: [] , hidden: true }, { ids: ['b1'] }, { ids: ['b1'], title: 'Todos iguales' }, { ids: Array.from({ length: 501 }, (_, i) => 'x' + i), hidden: true }])
      expect((await jefa('POST', '/books/batch', bad)).statusCode).toBe(400)
  })
  it('takes a change in several back, but not what came after', async () => {
    await jefa('PATCH', '/books/b1', { category: 'Mía', year: '1990' })
    const { undo } = (await jefa('POST', '/books/batch', { ids: ['b1', 'b2'], category: 'Cuentos', series: 'Mar', hidden: true })).json()
    await jefa('PATCH', '/books/b1', { language: 'ca' })
    expect((await jefa('POST', `/books/batch/${undo}/undo`)).json()).toEqual({ done: 2 })
    expect((await jefa('GET', '/books/b1')).json()).toMatchObject({ category: 'Mía', year: '1990', language: 'ca', state: 'visible' })
    const b2 = (await jefa('GET', '/books/b2')).json()
    expect(b2).toMatchObject({ category: 'Ensayo', state: 'visible', edited: false }); expect(b2.series).toBeUndefined()
    expect((await k.req('GET', '/books?q=mar', k.tokens.ana)).json().total).toBe(0)
    expect((await jefa('POST', `/books/batch/${undo}/undo`)).statusCode).toBe(404)
    expect((await jefa('POST', '/books/batch/x/undo')).statusCode).toBe(404)
    expect((await jefa('GET', '/log')).json().map((l: any) => l.action)).toContain('Deshacer varios')
  })
  it('taking it back does not take away a new file', async () => {
    const { undo } = (await jefa('POST', '/books/batch', { ids: ['b1'], category: 'Cuentos' })).json()
    await sendFile('PUT', '/admin/books/b1/file', PDF)
    await jefa('POST', `/books/batch/${undo}/undo`)
    expect((await jefa('GET', '/books/b1')).json()).toMatchObject({ category: 'Novela', newFile: true, format: 'pdf' })
    expect((await k.req('GET', '/books/b1/file', k.tokens.ana)).statusCode).toBe(200)
  })
  it('writes down who did what, also with people', async () => {
    const u = (await jefa('POST', '/users', { username: 'nuria', password: 'larga-larga', role: 'user' })).json()
    await jefa('PATCH', `/users/${u.id}`, { active: false }); await jefa('PATCH', `/users/${u.id}`, { password: 'secretisima' })
    await jefa('DELETE', `/users/${u.id}`)
    const log = await jefa('GET', '/log')
    expect(log.json().map((l: any) => [l.action, l.detail, l.username])).toEqual([['Borrar usuario', 'nuria', 'jefa'], ['Cambiar contraseña', 'nuria', 'jefa'], ['Desactivar usuario', 'nuria', 'jefa'], ['Crear usuario', 'nuria', 'jefa']])
    expect(log.body).not.toContain('secretisima')
    expect((await jefa('GET', `/log?before=${log.json()[1].id}`)).json().length).toBe(2)
  })
  it('is quick with ten thousand books', async () => {
    k.db.transaction(() => { for (let i = 0; i < 10_000; i++) seedBook(k.db, { id: `x${i}`, title: `Libro ${(i * 7919) % 9000}`, authors: [`Autor ${i % 900}`], addedAt: i }) })()
    for (const u of ['/books?filter=repeated', '/books?filter=nocover&page=150', '/books?sort=readers&page=150', '/overview']) {
      const t = performance.now()
      expect((await jefa('GET', u)).statusCode).toBe(200)
      expect(performance.now() - t, u).toBeLessThan(1500)
    }
  }, 60_000)
})

test('a database from the version before keeps its covers', () => {
  const file = join(mkdtempSync(join(tmpdir(), 'leer-')), 'db.sqlite'), db = openDb(file)
  seedBook(db, { id: 'a', title: 'Con portada' }); seedBook(db, { id: 'b', title: 'Sin portada' })
  db.exec("update books set cover_v = 1 where id = 'a'; drop index books_by_title; drop index books_by_author; drop index books_by_added; drop index books_by_category; drop index books_by_series; drop index books_same; alter table books drop column sort_title; alter table books drop column sort_author; create index books_category on books(category); create index books_added on books(added_at); drop index progress_book; drop index reports_book; drop index reading_sessions_started; alter table books drop column own_cover; alter table sessions drop column device; alter table sessions drop column used_at; drop table batches")
  db.pragma('user_version = 5'); db.close()
  expect(openDb(file).prepare('select id, own_cover from books order by id').all()).toEqual([{ id: 'a', own_cover: 1 }, { id: 'b', own_cover: 0 }])
})

describe('the devices of an account', () => {
  const devices = async (token = k.tokens.ana) => (await k.req('GET', '/me/devices', token)).json() as any[]
  test('say what they are and when they were used, and nothing of their token', async () => {
    const other = (await login('ana', 'clave-de-ana')).json().token
    await k.req('GET', '/me', other, undefined, { 'x-leer-device': encodeURIComponent('iPad de <b>Ñu</b>\n, iPadOS 26') })
    const all = await devices(), text = JSON.stringify(all)
    expect(all.length).toBe(2)
    expect(all.find(d => !d.current)).toEqual({ id: expect.any(String), device: 'iPad de bÑu/b, iPadOS 26', createdAt: expect.any(Number), usedAt: expect.any(Number), current: false })
    for (const h of k.db.prepare('select token_hash from sessions').pluck().all() as string[]) expect(text).not.toContain(h.slice(0, 12))
    expect(text).not.toContain(other)
  })
  test('one is closed without touching the others, nor those of someone else', async () => {
    const a = (await login('ana', 'clave-de-ana')).json().token, b = (await login('ana', 'clave-de-ana')).json().token
    const id = (await devices(a)).find(d => d.current).id
    expect((await k.req('DELETE', `/me/devices/${id}`, k.tokens.luis)).statusCode).toBe(404)
    expect((await k.req('DELETE', `/me/devices/${id}`, a)).statusCode).toBe(404) // one's own is closed by signing out
    expect((await k.req('DELETE', `/me/devices/${id}`, k.tokens.ana)).statusCode).toBe(200)
    expect((await k.req('GET', '/me', a)).statusCode).toBe(401)
    expect((await k.req('GET', '/me', b)).statusCode).toBe(200)
    expect((await k.req('GET', '/me', k.tokens.ana, undefined, { 'x-leer-device': '%' })).statusCode).toBe(200)
  })
})
test('the server says its version to those inside', async () => {
  expect((await k.req('GET', '/about')).statusCode).toBe(401)
  expect((await k.req('GET', '/about', k.tokens.ana)).json()).toMatchObject({ version: '2.3', database: 9 })
})
