import { beforeEach, describe, expect, it } from 'vitest'
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { crc32, deflateRawSync } from 'node:zlib'
import sharp from 'sharp'
import { faultOf, lookInside } from './library'
import { scanLibrary } from './scan'
import { API, makeKit, seedBook, seedProgress, type Kit } from './testkit'

export function zip(files: [string, string | Buffer][]): Buffer {
  const parts: Buffer[] = [], central: Buffer[] = []
  let at = 0
  for (const [name, content] of files) {
    const n = Buffer.from(name), raw = Buffer.from(content as any), d = deflateRawSync(raw), h = Buffer.alloc(26)
    h.writeUInt16LE(20, 0); h.writeUInt16LE(8, 4); h.writeUInt32LE(crc32(raw), 10); h.writeUInt32LE(d.length, 14); h.writeUInt32LE(raw.length, 18); h.writeUInt16LE(n.length, 22)
    parts.push(Buffer.from('PK\x03\x04', 'latin1'), h, n, d)
    const c = Buffer.alloc(14); c.writeUInt32LE(at, 10)
    central.push(Buffer.from('PK\x01\x02\x14\x00', 'latin1'), h, c, n)
    at += 30 + n.length + d.length
  }
  const dir = Buffer.concat(central), end = Buffer.alloc(18)
  end.writeUInt16LE(files.length, 4); end.writeUInt16LE(files.length, 6); end.writeUInt32LE(dir.length, 8); end.writeUInt32LE(at, 12)
  return Buffer.concat([...parts, dir, Buffer.from('PK\x05\x06', 'latin1'), end])
}
const CONTAINER = '<container><rootfiles><rootfile full-path="OPS/b.opf" media-type="x"/></rootfiles></container>'
const epub = (title: string, o: { cover?: Buffer; chapter?: boolean; author?: string } = {}) => zip([
  ['mimetype', 'application/epub+zip'], ['META-INF/container.xml', CONTAINER],
  ['OPS/b.opf', `<package><metadata><dc:title>${title}</dc:title><dc:creator opf:role="aut">${o.author ?? 'Olmo, Marcos'}</dc:creator><dc:language>es-ES</dc:language><dc:date>2019-04-01</dc:date><dc:description>&lt;p&gt;Un faro &amp;amp; una bahía&lt;/p&gt;</dc:description><meta name="calibre:series" content="Bahía"/><meta name="calibre:series_index" content="2.0"/></metadata><manifest><item id="c" href="cap%201.xhtml" media-type="application/xhtml+xml"/>${o.cover ? '<item id="p" href="p.png" media-type="image/png" properties="cover-image"/>' : ''}</manifest><spine><itemref idref="c"/></spine></package>`],
  ...(o.chapter === false ? [] : [['OPS/cap 1.xhtml', '<html/>'] as [string, string]]), ...(o.cover ? [['OPS/p.png', o.cover] as [string, Buffer]] : []),
])
const png = () => sharp({ create: { width: 60, height: 90, channels: 3, background: '#a33' } }).png().toBuffer()

let k: Kit
beforeEach(async () => { k = await makeKit() })
const raw = { 'content-type': 'application/octet-stream' }
const send = (method: string, url: string, body: Buffer, token = k.tokens.jefa) => k.req(method, url, token, body, raw)
function folder(name: string, content: Buffer | string = epub('Orilla norte')) {
  mkdirSync(join(k.booksDir, 'General', name), { recursive: true })
  writeFileSync(join(k.booksDir, 'General', name, 'b.epub'), content)
}

describe('lo que dice un epub', () => {
  it('se lee sin desempaquetarlo entero', async () => {
    const f = join(k.dataDir, 'a.epub')
    writeFileSync(f, epub('Orilla &amp; norte', { cover: await png() }))
    const i = lookInside(f)
    expect(i).toMatchObject({ title: 'Orilla & norte', authors: ['Marcos Olmo'], language: 'es', year: '2019', series: 'Bahía 2' })
    expect(i.description).toContain('Un faro'); expect(i.description).not.toContain('<')
    expect(i.cover!.length).toBeGreaterThan(50)
  })
  it('y si está roto, se dice por qué', () => {
    const f = join(k.dataDir, 'a'), whole = epub('X')
    const why = (b: Buffer | string, t: 'epub' | 'pdf' = 'epub') => { writeFileSync(f, b); return faultOf(f, t) }
    expect(why(whole)).toBeNull()
    expect(why(whole.subarray(0, whole.length - 200))).toBe('El archivo está incompleto o dañado')
    expect(why('hola')).toBe('El archivo está incompleto o dañado')
    expect(why('')).toBe('El archivo está incompleto o dañado')
    expect(why(zip([['a', 'b']]))).toBe('No es un epub válido: le falta el índice')
    expect(why(epub('X', { chapter: false }))).toBe('Le faltan los capítulos')
    expect(why('%PDF-1.4 … startxref 0 %%EOF', 'pdf')).toBeNull()
    expect(why('%PDF-1.4 cortado', 'pdf')).toBe('El PDF está cortado')
    expect(faultOf(join(k.dataDir, 'nada'), 'pdf')).toBe('El archivo no se puede leer')
  })
})

describe('cuidar los libros', () => {
  it('solo quien administra', async () => {
    seedBook(k.db, { id: 'b', title: 'T' })
    for (const [m, u] of [['GET', '/admin/books'], ['GET', '/admin/overview'], ['GET', '/admin/reviews'], ['GET', '/admin/reports'], ['GET', '/admin/log'], ['POST', '/admin/check'], ['POST', '/admin/backup'], ['DELETE', '/admin/books/b'], ['POST', '/admin/books/b/restore']]) {
      expect((await k.req(m, u, k.tokens.ana)).statusCode, u).toBe(403)
      expect((await k.req(m, u)).statusCode, u).toBe(401)
    }
    expect((await k.req('PATCH', '/admin/books/b', k.tokens.ana, { title: 'X' })).statusCode).toBe(403)
    expect((await send('POST', '/admin/books?name=a.epub', epub('X'), k.tokens.ana)).statusCode).toBe(403)
    expect((await send('PUT', '/admin/books/b/file', epub('X'), k.tokens.ana)).statusCode).toBe(403)
    expect((await send('PUT', '/admin/books/b/cover', await png(), k.tokens.ana)).statusCode).toBe(403)
  })
  it('lo corregido se queda aunque se vuelva a mirar la carpeta, y se puede deshacer', async () => {
    folder('Orila nrte (Bahía 2) Marcos Olmo')
    scanLibrary(k.db, k.booksDir, k.dataDir)
    const id = k.db.prepare('select id from books').pluck().get() as string
    const r = await k.req('PATCH', `/admin/books/${id}`, k.tokens.jefa, { title: 'Orilla norte', authors: ['Marcos Olmo', 'Tere Paz'], category: 'Novela', year: '2019', series: '' })
    expect(r.json()).toMatchObject({ title: 'Orilla norte', authors: ['Marcos Olmo', 'Tere Paz'], category: 'Novela', year: '2019', edited: true, state: 'visible' })
    expect(r.json().series).toBeUndefined()
    expect(scanLibrary(k.db, k.booksDir, k.dataDir)).toEqual({ added: 0, updated: 0, missing: 0 })
    for (const q of ['orilla', 'orila', 'tere']) expect((await k.req('GET', `/books?q=${q}`, k.tokens.ana)).json().total, q).toBe(1)
    expect((await k.req('PATCH', `/admin/books/${id}`, k.tokens.jefa, { title: '  ' })).statusCode).toBe(400)
    const back = (await k.req('POST', `/admin/books/${id}/restore`, k.tokens.jefa)).json()
    expect(back).toMatchObject({ title: 'Orila nrte', series: 'Bahía 2', category: 'General', edited: false })
    expect(scanLibrary(k.db, k.booksDir, k.dataDir)).toEqual({ added: 0, updated: 0, missing: 0 })
    expect((await k.req('GET', '/books?q=tere', k.tokens.ana)).json().total).toBe(0)
  })
  it('un libro retirado no lo ve nadie, tampoco tras mirar la carpeta', async () => {
    folder('Uno'); scanLibrary(k.db, k.booksDir, k.dataDir)
    const id = k.db.prepare('select id from books').pluck().get() as string
    await k.req('PATCH', `/admin/books/${id}`, k.tokens.jefa, { hidden: true })
    expect(scanLibrary(k.db, k.booksDir, k.dataDir)).toEqual({ added: 0, updated: 0, missing: 0 })
    expect((await k.req('GET', `/books/${id}`, k.tokens.ana)).statusCode).toBe(404)
    expect((await k.req('GET', `/books/${id}/file`, k.tokens.ana)).statusCode).toBe(404)
    expect((await k.req('GET', '/admin/books?filter=hidden', k.tokens.jefa)).json().items).toMatchObject([{ id, state: 'hidden' }])
    await k.req('PATCH', `/admin/books/${id}`, k.tokens.jefa, { hidden: false })
    expect((await k.req('GET', `/books/${id}`, k.tokens.ana)).statusCode).toBe(200)
    expect((await k.req('DELETE', `/admin/books/${id}`, k.tokens.jefa)).statusCode).toBe(400)
  })
  it('subir uno: llega oculto, con sus datos y su portada, y avisa de los parecidos', async () => {
    seedBook(k.db, { id: 'viejo', title: 'Orilla norte', authors: ['Marcos Olmo'] })
    const file = epub('Orilla norte', { cover: await png() })
    const { book, similar } = (await send('POST', '/admin/books?name=x.epub', file)).json()
    expect(book).toMatchObject({ title: 'Orilla norte', authors: ['Marcos Olmo'], series: 'Bahía 2', state: 'hidden', sent: true, hasCover: true, format: 'epub', sizeBytes: file.length })
    expect(similar.map((b: any) => b.id)).toEqual(['viejo'])
    expect((await k.req('GET', `/books/${book.id}`, k.tokens.ana)).statusCode).toBe(404)
    for (const u of ['', '/file', '/cover']) expect((await k.req('GET', `/books/${book.id}${u}`, k.tokens.jefa)).statusCode).toBe(200)
    await k.req('PATCH', `/admin/books/${book.id}`, k.tokens.jefa, { hidden: false, category: 'Novela' })
    folder('Otra'); scanLibrary(k.db, k.booksDir, k.dataDir)
    expect((await k.req('GET', `/books/${book.id}/file`, k.tokens.ana)).rawPayload.equals(file)).toBe(true)
    expect((await k.req('GET', `/books/${book.id}/cover`, k.tokens.ana)).statusCode).toBe(200)
    expect(readdirSync(k.booksDir)).toEqual(['General']) // nothing of what was sent
    expect((await k.req('DELETE', `/admin/books/${book.id}`, k.tokens.jefa)).statusCode).toBe(200)
    expect(readdirSync(join(k.dataDir, 'libros'))).toEqual([])
    // The other one is in no folder, so looking at them put it away.
    expect((await k.req('GET', '/books?q=orilla', k.tokens.ana)).json().total).toBe(0)
  })
  it('lo que no es un libro no entra ni deja restos', async () => {
    for (const b of [Buffer.from('hola'), epub('X').subarray(0, 300), Buffer.alloc(0)]) expect((await send('POST', '/admin/books?name=a.epub', b)).statusCode).toBe(400)
    expect((await k.req('POST', '/admin/books?name=a', k.tokens.jefa, {})).statusCode).toBe(400)
    expect(readdirSync(join(k.dataDir, 'llegando'))).toEqual([])
    expect(k.db.prepare('select count(*) from books').pluck().get()).toBe(0)
    const pdf = await send('POST', `/admin/books?name=${encodeURIComponent('../../Guía_de mareas.pdf')}`, Buffer.from('%PDF-1.4 startxref %%EOF'))
    expect(pdf.json().book).toMatchObject({ title: 'Guía de mareas', format: 'pdf' })
  })
  it('cambiar el archivo conserva por dónde iba cada uno', async () => {
    folder('Uno'); scanLibrary(k.db, k.booksDir, k.dataDir)
    const id = k.db.prepare('select id from books').pluck().get() as string, next = epub('Otro contenido distinto')
    seedProgress(k.db, k.ids.ana, id, 0.4, 5)
    for (let i = 0; i < 2; i++) expect((await send('PUT', `/admin/books/${id}/file`, next)).json()).toMatchObject({ id, newFile: true, sizeBytes: next.length })
    expect(readdirSync(join(k.dataDir, 'cambiados'))).toHaveLength(1)
    expect(scanLibrary(k.db, k.booksDir, k.dataDir)).toEqual({ added: 0, updated: 0, missing: 0 })
    expect((await k.req('GET', `/books/${id}/file`, k.tokens.ana)).rawPayload.equals(next)).toBe(true)
    expect((await k.req('GET', `/books/${id}`, k.tokens.ana)).json().progress).toBe(0.4)
    await k.req('POST', `/admin/books/${id}/restore`, k.tokens.jefa)
    expect((await k.req('GET', `/books/${id}/file`, k.tokens.ana)).rawPayload.equals(readFileSync(join(k.booksDir, 'General', 'Uno', 'b.epub')))).toBe(true)
    expect(readdirSync(join(k.dataDir, 'cambiados'))).toEqual([])
  })
  it('la portada cambia y se nota', async () => {
    seedBook(k.db, { id: 'b', title: 'T' })
    expect((await k.req('GET', '/books/b/cover', k.tokens.ana)).statusCode).toBe(404)
    expect((await send('PUT', '/admin/books/b/cover', Buffer.from('no'))).statusCode).toBe(400)
    expect((await send('PUT', '/admin/books/b/cover', await png())).json()).toMatchObject({ coverV: 1, hasCover: true })
    expect((await k.req('GET', '/books/b/cover', k.tokens.ana)).statusCode).toBe(200)
    expect((await k.req('GET', '/books/b', k.tokens.ana)).json().coverV).toBe(1)
    expect(readdirSync(join(k.dataDir, 'portadas'))).toEqual(['b.jpg'])
  })
  it('la revisión encuentra los rotos', async () => {
    folder('Bien'); folder('Mal', epub('Y').subarray(0, 400)); scanLibrary(k.db, k.booksDir, k.dataDir)
    await k.req('POST', '/admin/check', k.tokens.jefa)
    let o: any
    for (let i = 0; i < 50; i++) { o = (await k.req('GET', '/admin/overview', k.tokens.jefa)).json(); if (!o.check.running) break; await new Promise(r => setTimeout(r, 20)) }
    expect(o).toMatchObject({ books: 2, epub: 2, pdf: 0, faults: 1, noCover: 2, users: 3, check: { done: 2, total: 2 } })
    expect((await k.req('GET', '/admin/books?filter=faults', k.tokens.jefa)).json().items[0].fault).toBe('El archivo está incompleto o dañado')
    const { name } = (await k.req('POST', '/admin/backup', k.tokens.jefa)).json()
    expect(existsSync(join(k.dataDir, 'backups', name))).toBe(true)
    expect((await k.req('GET', '/admin/log', k.tokens.jefa)).json().map((l: any) => [l.action, l.username])).toEqual([['Copia de seguridad', 'jefa'], ['Revisar libros', 'jefa']])
  })
  it('los repetidos', async () => {
    seedBook(k.db, { id: '1', title: 'Sal', authors: ['Eva'] }); seedBook(k.db, { id: '2', title: 'sal', authors: ['Eva'] }); seedBook(k.db, { id: '3', title: 'Sal', authors: ['Leo'] })
    expect((await k.req('GET', '/admin/books?filter=repeated', k.tokens.jefa)).json().items.map((b: any) => b.id)).toEqual(['1', '2'])
  })
})

describe('reseñas y avisos', () => {
  it('se leen entre todos y se pueden retirar', async () => {
    seedBook(k.db, { id: 'b', title: 'T' })
    expect((await k.req('PUT', '/books/b/review', k.tokens.ana, { stars: 0, text: ' ' })).statusCode).toBe(400)
    expect((await k.req('PUT', '/books/nada/review', k.tokens.ana, { stars: 4, text: '' })).statusCode).toBe(404)
    await k.req('PUT', '/books/b/review', k.tokens.ana, { stars: 2, text: 'Mal' }); await k.req('PUT', '/books/b/review', k.tokens.ana, { stars: 4, text: 'Bien' })
    expect((await k.req('GET', '/books/b/reviews', k.tokens.luis)).json()).toMatchObject([{ username: 'ana', stars: 4, text: 'Bien', mine: false }])
    expect((await k.req('GET', '/admin/reviews', k.tokens.jefa)).json()).toMatchObject([{ username: 'ana', book: { id: 'b' } }])
    await k.req('PATCH', `/admin/reviews/${k.ids.ana}/b`, k.tokens.jefa, { removed: true })
    expect((await k.req('GET', '/books/b/reviews', k.tokens.luis)).json()).toEqual([])
    expect((await k.req('GET', '/books/b/reviews', k.tokens.ana)).json()).toMatchObject([{ removed: true, mine: true }])
    await k.req('DELETE', '/books/b/review', k.tokens.ana); await k.req('PUT', '/books/b/review', k.tokens.ana, { stars: 1, text: 'Otra vez' })
    expect((await k.req('GET', '/books/b/reviews', k.tokens.luis)).json()).toEqual([])
  })
  it('avisar de un libro y que te contesten', async () => {
    seedBook(k.db, { id: 'b', title: 'T' })
    const body = { id: 'x', bookId: 'b', kind: 'broken', note: 'No abre' }
    expect((await k.req('PUT', '/reports/x', k.tokens.ana, body)).statusCode).toBe(200)
    expect((await k.req('PUT', '/reports/x', k.tokens.luis, body)).statusCode).toBe(404)
    expect((await k.req('PUT', '/reports/y', k.tokens.ana, { ...body, id: 'y', kind: 'raro' })).statusCode).toBe(400)
    expect((await k.req('GET', '/admin/reports', k.tokens.jefa)).json()).toMatchObject([{ id: 'x', kind: 'broken', note: 'No abre', username: 'ana', book: { id: 'b' }, status: 'pending' }])
    expect((await k.req('GET', '/admin/books', k.tokens.jefa)).json().items[0].reports).toBe(1)
    await k.req('PATCH', '/admin/reports/x', k.tokens.jefa, { status: 'done', reply: 'Arreglado' })
    expect((await k.req('GET', '/reports', k.tokens.ana)).json()).toMatchObject([{ status: 'done', reply: 'Arreglado' }])
    expect((await k.req('GET', '/reports', k.tokens.luis)).json()).toEqual([])
  })
})
void API
