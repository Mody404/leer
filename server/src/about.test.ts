import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { beforeEach, describe, expect, test } from 'vitest'
import { aboutIn, readAbouts } from './about'
import { find, type Get } from './finder'
import { scanLibrary } from './scan'
import { makeKit, seedBook, zip, type Kit } from './testkit'

const LONG = 'Clara vuelve al pueblo de su abuela para vender la casa del faro, y encuentra una carta que nadie abrió en cuarenta años.'
const epub = (o: { description?: string; page?: [string, string]; chapter?: string } = {}) => zip([
  ['mimetype', 'application/epub+zip'], ['META-INF/container.xml', '<container><rootfiles><rootfile full-path="OPS/b.opf" media-type="x"/></rootfiles></container>'],
  ['OPS/b.opf', `<package><metadata><dc:title>Orilla</dc:title>${o.description === undefined ? '' : `<dc:description>${o.description}</dc:description>`}</metadata><manifest>${o.page ? `<item id="s" href="${o.page[0]}" media-type="application/xhtml+xml"/>` : ''}<item id="c" href="c.xhtml" media-type="application/xhtml+xml"/></manifest><spine>${o.page ? '<itemref idref="s"/>' : ''}<itemref idref="c"/></spine></package>`],
  ...(o.page ? [[`OPS/${o.page[0]}`, o.page[1]] as [string, string]] : []), ['OPS/c.xhtml', o.chapter ?? '<html><body><h1>Uno</h1><p>Era de noche.</p></body></html>'],
])
let k: Kit
beforeEach(async () => { k = await makeKit() })
const put = (name: string, content: Buffer, meta?: object) => {
  const d = join(k.booksDir, 'General', name); mkdirSync(d, { recursive: true })
  writeFileSync(join(d, 'b.epub'), content); if (meta) writeFileSync(join(d, 'metadata.json'), JSON.stringify(meta))
  return join(d, 'b.epub')
}
const about = (title: string) => k.db.prepare('select description from books where title = ?').pluck().get(title)

describe('el resumen que un epub lleva dentro', () => {
  test('de su ficha, con sus párrafos y sin etiquetas', () => {
    expect(aboutIn(put('a', epub({ description: `&lt;p&gt;${LONG}&lt;/p&gt;&lt;p&gt;Segunda &amp;amp; última.&lt;/p&gt;` })))).toBe(`${LONG}\nSegunda & última.`)
    expect(aboutIn(put('b', epub({ description: `<![CDATA[<div>${LONG}</div>]]>` })))).toBe(LONG)
  })
  test('de su página de sinopsis, por su nombre o por su título', () => {
    expect(aboutIn(put('a', epub({ page: ['Sinopsis.xhtml', `<html><head><title>x</title><style>p{}</style></head><body><h2>Sinopsis</h2><p>${LONG}</p></body></html>`] })))).toBe(LONG)
    expect(aboutIn(put('b', epub({ page: ['x1.xhtml', `<html><head><title>Orilla</title></head><body><p class="t">SINOPSIS</p>\n<p>${LONG.replace(' pueblo', '\n  pueblo')}</p></body></html>`] })))).toBe(LONG)
  })
  test('nada, si no lo tiene, es muy corto o no es un resumen', () => {
    expect(aboutIn(put('a', epub()))).toBeNull()
    expect(aboutIn(put('b', epub({ description: 'Novela' })))).toBeNull()
    expect(aboutIn(put('c', epub({ page: ['sinopsis.xhtml', '<html><body><img src="s.jpg"/></body></html>'] })))).toBeNull()
    expect(aboutIn(put('d', epub({ chapter: `<html><body><p>La sinopsis de la obra era mala. ${LONG}</p></body></html>` })))).toBeNull()
    expect(aboutIn(put('e', epub({ page: ['sinopsis.xhtml', `<html><body><p>${LONG.repeat(80)}</p></body></html>`] })))).toBeNull()
    expect(aboutIn(put('g', epub({ page: ['toc.xhtml', `<html><body><p>Índice</p><p>Sinopsis</p>${Array.from({ length: 20 }, (_, i) => `<p>Capítulo ${i}</p>`).join('')}</body></html>`] })))).toBeNull()
    expect(aboutIn(put('f', Buffer.from('roto')))).toBeNull()
  })
  test('llena los que no lo tienen, se queda tras otra lectura y no toca lo escrito', async () => {
    put('Uno', epub({ description: LONG }), { title: 'Uno' }); put('Dos', epub({ description: LONG }), { title: 'Dos', description: 'El de la ficha' }); put('Tres', epub(), { title: 'Tres' })
    scanLibrary(k.db, k.booksDir, k.dataDir)
    expect(await readAbouts(k.db, k.booksDir, k.dataDir)).toBe(1)
    expect([about('Uno'), about('Dos'), about('Tres')]).toEqual([LONG, 'El de la ficha', null])
    expect(scanLibrary(k.db, k.booksDir, k.dataDir)).toMatchObject({ added: 0, updated: 0 })
    expect(about('Uno')).toBe(LONG)
    // Each file is opened once.
    expect(await readAbouts(k.db, k.booksDir, k.dataDir)).toBe(0)
    expect(k.db.prepare('select count(*) from inside').pluck().get()).toBe(2)
  })
  test('lo que alguien ha borrado a propósito sigue borrado', async () => {
    put('Uno', epub({ description: LONG }), { title: 'Uno', description: 'Malo' })
    scanLibrary(k.db, k.booksDir, k.dataDir)
    const id = k.db.prepare('select id from books').pluck().get() as string
    expect((await k.req('PATCH', `/admin/books/${id}`, k.tokens.jefa, { description: '' })).statusCode).toBe(200)
    await readAbouts(k.db, k.booksDir, k.dataDir); scanLibrary(k.db, k.booksDir, k.dataDir)
    expect(about('Uno')).toBeNull()
  })
  test('al cambiar el archivo se vuelve a mirar', async () => {
    put('Uno', epub(), { title: 'Uno' }); scanLibrary(k.db, k.booksDir, k.dataDir); await readAbouts(k.db, k.booksDir, k.dataDir)
    put('Uno', epub({ description: LONG })); scanLibrary(k.db, k.booksDir, k.dataDir)
    expect(await readAbouts(k.db, k.booksDir, k.dataDir)).toBe(1)
  })
})

describe('lo que han encontrado los catálogos', () => {
  test('se enseña a quien abre el libro mientras no se descarte', async () => {
    seedBook(k.db, { id: 'b', title: 'Orilla' })
    k.db.prepare("insert into finds(book_id, state, description, source, at) values ('b', 'found', ?, 'Apple Books', 1)").run(LONG)
    const see = async () => (await k.req('GET', '/books/b', k.tokens.ana)).json().description
    expect(await see()).toBe(LONG)
    await k.req('POST', '/admin/finds/dismiss', k.tokens.jefa, { ids: ['b'] })
    expect(await see()).toBeUndefined()
  })
  test('si con el subtítulo no sale, se pregunta sin él', async () => {
    const asked: string[] = []
    const get: Get = async u => { const t = new URL(u).searchParams.get('term') ?? ''; asked.push(t); return Buffer.from(JSON.stringify(t === 'Orilla norte Marcos Olmo' ? { results: [{ trackName: 'Orilla norte', artistName: 'Marcos Olmo', description: LONG }] } : { results: [], docs: [] })) }
    expect((await find({ title: 'Orilla norte: una historia del mar', authors: ['Marcos Olmo'], language: 'es' }, get))?.description).toBe(LONG)
    expect(asked.filter(Boolean)).toHaveLength(2)
  })
})
