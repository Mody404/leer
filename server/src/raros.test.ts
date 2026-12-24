import { afterEach, beforeEach, describe, expect, test } from 'vitest'
import { existsSync, mkdirSync, mkdtempSync, renameSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import sharp from 'sharp'
import { aboutIn } from './about'
import { faultOf, lookInside } from './library'
import { scanLibrary } from './scan'
import { makeKit, seedBook, zip, type Kit } from './testkit'

const file = join(mkdtempSync(join(tmpdir(), 'leer-raros-')), 'x.epub')
const ONE = '<item id="a" href="a.xhtml" media-type="application/xhtml+xml"/><itemref idref="a"/>'
const epub = (opf: string, page = '<p>Uno</p>', box = '<container><rootfile full-path="O/c.opf"/></container>') => zip([['META-INF/container.xml', box], ['O/c.opf', opf], ['O/a.xhtml', page]])

describe('odd epubs', () => {
  test('an apostrophe does not cut what is in quotes', () => {
    writeFileSync(file, epub(`${ONE}<meta name="calibre:series" content="L'amica geniale"/><meta name='calibre:series_index' content='2.0'/>`))
    expect(lookInside(file).series).toBe("L'amica geniale 2")
  })
  test('the names may carry any prefix', () => {
    writeFileSync(file, epub('<ns0:item id="a" href="a.xhtml"/><ns0:itemref idref="a"/><dc:title>Bahía</dc:title>', '', '<ns1:container><ns1:rootfile full-path="O/c.opf"/></ns1:container>'))
    expect(lookInside(file).title).toBe('Bahía')
  })
  test('what is left open thousands of times does not hold the server', () => {
    const n = 200_000, bad = ['<title>', '<title ', '<dc:description>', '<item ', '<meta '].map(t => epub(t.repeat(n / t.length) + ONE))
    bad.push(epub(ONE, '<'.repeat(250_000)), epub(ONE, '<style>'.repeat(30_000)), epub(ONE, '', '<rootfile '.repeat(n / 10)))
    const from = Date.now()
    for (const b of bad) { writeFileSync(file, b); faultOf(file, 'epub'); aboutIn(file) }
    expect(Date.now() - from).toBeLessThan(3000)
  })
  test('what it says of itself fits where a book is edited', () => {
    writeFileSync(file, epub(`${ONE}<dc:description>${'a '.repeat(30_000)}</dc:description><dc:language>${'?'.repeat(90)}</dc:language>${'<dc:creator>Ana</dc:creator>'.repeat(50)}`))
    const i = lookInside(file)
    expect([i.description!.length, i.language!.length, i.authors.length]).toEqual([20_000, 20, 20])
  })
})

describe('the folder changes under it', () => {
  let k: Kit, folder: string, id: string
  const jefa = (m: string, u: string, body?: unknown, h = {}) => k.req(m, `/admin${u}`, k.tokens.jefa, body, h)
  const scan = () => scanLibrary(k.db, k.booksDir, k.dataDir), raw = { 'content-type': 'application/octet-stream' }
  const paint = async (background: string) => sharp({ create: { width: 300, height: 450, channels: 3, background } }).jpeg().toBuffer()
  const red = async () => { const r = await k.req('GET', `/books/${id}/cover`, k.tokens.ana); return r.statusCode === 200 ? (await sharp(r.rawPayload).stats()).channels[0].mean > 128 : null }
  const book = () => k.db.prepare('select * from books').get() as any
  beforeEach(async () => {
    k = await makeKit(); folder = join(k.booksDir, 'Novela', 'Uno'); mkdirSync(folder, { recursive: true })
    writeFileSync(join(folder, 'uno.epub'), epub(ONE)); writeFileSync(join(folder, 'cover.jpg'), await paint('#f00')); scan(); id = book().id
  })
  afterEach(() => k.app.close())

  test('another cover is seen, and the apps are told', async () => {
    expect(await red()).toBe(true); expect(scan()).toEqual({ added: 0, updated: 0, missing: 0 }); expect(book().cover_v).toBe(0)
    await new Promise(r => setTimeout(r, 20))
    writeFileSync(join(folder, 'cover.jpg'), await paint('#00f')); scan()
    expect(book()).toMatchObject({ cover_v: 1, own_cover: 0 }); expect(await red()).toBe(false)
    scan(); expect(book().cover_v).toBe(1)
    rmSync(join(folder, 'cover.jpg')); scan(); expect(await red()).toBe(null)
  })
  test('one put by hand stays, whatever the folder does', async () => {
    await jefa('PUT', `/books/${id}/cover`, await paint('#00f'), raw); expect(await red()).toBe(false)
    writeFileSync(join(folder, 'cover.jpg'), await paint('#f00')); scan()
    expect(await red()).toBe(false); expect(book().cover_v).toBe(1)
  })
  test('a mended file is no longer said to be broken', async () => {
    k.db.prepare('insert into faults(book_id, reason, found_at) values (?,?,1)').run(id, 'Roto'); scan()
    expect((await jefa('GET', `/books/${id}`)).json().fault).toBe('Roto')
    writeFileSync(join(folder, 'uno.epub'), epub(`${ONE}<dc:title>Entero</dc:title>`)); scan()
    expect((await jefa('GET', `/books/${id}`)).json().fault).toBeUndefined()
  })
  test('leaving it as it was does not delete the only file left', async () => {
    await jefa('PUT', `/books/${id}/file`, epub(ONE), raw); await jefa('PATCH', `/books/${id}`, { title: 'Otro' })
    renameSync(folder, `${folder}-lejos`); rmSync(`${folder}-lejos`, { recursive: true })
    mkdirSync(join(k.booksDir, 'Novela', 'Vacía')); scan()
    expect((await jefa('POST', `/books/${id}/restore`)).json()).toMatchObject({ title: 'Uno', newFile: true })
    expect(existsSync(join(k.dataDir, book().path.slice(1)))).toBe(true)
    expect((await k.req('GET', `/books/${id}/file`, k.tokens.ana)).statusCode).toBe(200); scan()
    expect(book()).toMatchObject({ title: 'Uno', missing: 0 })
  })
})

test('a day that is out of any calendar is turned down', async () => {
  const k = await makeKit()
  for (const d of ['0000-01-01', '0001-01-01']) expect((await k.req('GET', `/recap?period=week&date=${d}`, k.tokens.ana)).statusCode).toBe(400)
  expect((await k.req('GET', '/recap?period=week&date=9999-12-31', k.tokens.ana)).statusCode).toBe(400)
  await k.app.close()
})

test('looking for signs alone finds nothing, instead of everything', async () => {
  const k = await makeKit(), total = async (u: string, t: string) => (await k.req('GET', u, t)).json().total
  seedBook(k.db, { id: 'b', title: '¿Qué?' })
  for (const [q, n] of [['¿?', 0], ['  ', 1], ['¿que', 1]] as const) for (const [u, t] of [['/books', k.tokens.ana], ['/admin/books', k.tokens.jefa]]) expect(await total(`${u}?q=${encodeURIComponent(q)}`, t), q).toBe(n)
  await k.app.close()
})
