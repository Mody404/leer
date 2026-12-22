import { beforeEach, describe, expect, test } from 'vitest'
import { mkdirSync, mkdtempSync, rmSync, utimesSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import type Database from 'better-sqlite3'
import { openDb } from './db'
import { scanLibrary } from './scan'

let dir: string
let db: Database.Database

function book(category: string, folder: string, files: Record<string, string | number>) {
  const p = join(dir, category, folder)
  mkdirSync(p, { recursive: true })
  for (const [name, content] of Object.entries(files)) {
    writeFileSync(join(p, name), typeof content === 'number' ? Buffer.alloc(content, 1) : content)
  }
  return p
}
const meta = (o: object) => JSON.stringify(o)
const all = () => db.prepare('select * from books order by title').all() as any[]

beforeEach(() => {
  dir = mkdtempSync(join(tmpdir(), 'leer-books-'))
  db = openDb(':memory:')
})

describe('scanLibrary', () => {
  test('indexes a book folder with its metadata', () => {
    book('Clásicos', 'Quijote', {
      'q.epub': 100,
      'cover.jpg': 10,
      'metadata.json': meta({ title: 'Don Quijóte', authors: ['Cervantes, Miguel de'], series: ['Caballerías'], description: 'd', language: 'es', publishedYear: '1605' }),
    })
    expect(scanLibrary(db, dir)).toEqual({ added: 1, updated: 0, missing: 0 })
    const [b] = all()
    expect(b).toMatchObject({
      category: 'Clásicos', title: 'Don Quijóte', series: 'Caballerías', description: 'd', language: 'es', year: '1605',
      format: 'epub', size_bytes: 100, has_cover: 1, missing: 0, author_sort: 'Cervantes, Miguel de',
    })
    expect(JSON.parse(b.authors)).toEqual(['Miguel de Cervantes'])
    expect(b.id).toMatch(/^[0-9a-f]{16}$/)
    expect(b.path).toBe(join('Clásicos', 'Quijote', 'q.epub'))
  })

  test('the id depends only on the folder path, so it is stable across scans', () => {
    book('A', 'Uno', { 'a.epub': 5 })
    scanLibrary(db, dir)
    const id = all()[0].id
    db.prepare('delete from books').run()
    scanLibrary(db, dir)
    expect(all()[0].id).toBe(id)
  })

  test('prefers epub over pdf, and the larger file among equals', () => {
    book('A', 'Mixto', { 'a.pdf': 500, 'b.epub': 10 })
    book('A', 'Dos epub', { 'small.epub': 10, 'BIG.EPUB': 90 })
    scanLibrary(db, dir)
    const byTitle = Object.fromEntries(all().map(b => [b.title, b]))
    expect(byTitle['Mixto']).toMatchObject({ format: 'epub', size_bytes: 10 })
    expect(byTitle['Dos epub']).toMatchObject({ format: 'epub', size_bytes: 90 })
  })

  test('a pdf-only folder is a pdf book', () => {
    book('A', 'Manual', { 'm.PDF': 20 })
    scanLibrary(db, dir)
    expect(all()[0]).toMatchObject({ format: 'pdf', title: 'Manual' })
  })

  test('missing, invalid or title-less metadata falls back to the folder name', () => {
    book('A', 'Sin meta', { 'a.epub': 5 })
    book('A', 'Meta rota', { 'a.epub': 5, 'metadata.json': '{not json' })
    book('A', 'Sin titulo', { 'a.epub': 5, 'metadata.json': meta({ authors: ['X'] }) })
    book('A', 'Tipos raros', { 'a.epub': 5, 'metadata.json': meta({ title: 42, authors: 'no-list', series: [{ name: 'Saga' }] }) })
    expect(() => scanLibrary(db, dir)).not.toThrow()
    const titles = all().map(b => b.title).sort()
    expect(titles).toEqual(['Meta rota', 'Sin meta', 'Sin titulo', 'Tipos raros'])
    const raros = all().find(b => b.title === 'Tipos raros')
    expect(JSON.parse(raros.authors)).toEqual([])
    expect(raros.series).toBe('Saga')
    expect(all().find(b => b.title === 'Sin meta').has_cover).toBe(0)
  })

  test('a zero-byte file does not make a book; loose files are ignored', () => {
    book('A', 'Vacío', { 'a.epub': '' })
    mkdirSync(join(dir, 'B'), { recursive: true })
    writeFileSync(join(dir, 'suelto.epub'), 'x')
    writeFileSync(join(dir, 'B', 'suelto.epub'), 'x')
    expect(scanLibrary(db, dir)).toEqual({ added: 0, updated: 0, missing: 0 })
  })

  test('added_at is the modification time of the book file', () => {
    const p = book('A', 'Fecha', { 'a.epub': 5 })
    utimesSync(join(p, 'a.epub'), 1_700_000_000, 1_700_000_000)
    scanLibrary(db, dir)
    expect(all()[0].added_at).toBe(1_700_000_000_000)
  })

  test('rescanning without changes reports nothing', () => {
    book('A', 'Uno', { 'a.epub': 5, 'metadata.json': meta({ title: 'Uno' }) })
    scanLibrary(db, dir)
    expect(scanLibrary(db, dir)).toEqual({ added: 0, updated: 0, missing: 0 })
  })

  test('a changed title is an update and the search index follows', () => {
    const p = book('A', 'Uno', { 'a.epub': 5, 'metadata.json': meta({ title: 'Viejo' }) })
    scanLibrary(db, dir)
    writeFileSync(join(p, 'metadata.json'), meta({ title: 'Nuevo' }))
    expect(scanLibrary(db, dir)).toEqual({ added: 0, updated: 1, missing: 0 })
    const hits = (q: string) => db.prepare('select count(*) c from books_fts where books_fts match ?').get(q) as any
    expect(hits('nuevo').c).toBe(1)
    expect(hits('viejo').c).toBe(0)
  })

  test('a vanished book is marked missing, kept, and comes back', () => {
    const p = book('A', 'Uno', { 'a.epub': 5 })
    scanLibrary(db, dir)
    rmSync(p, { recursive: true })
    expect(scanLibrary(db, dir)).toEqual({ added: 0, updated: 0, missing: 1 })
    expect(all()[0].missing).toBe(1)
    expect(scanLibrary(db, dir)).toEqual({ added: 0, updated: 0, missing: 0 })
    book('A', 'Uno', { 'a.epub': 5 })
    expect(scanLibrary(db, dir)).toEqual({ added: 0, updated: 1, missing: 0 })
    expect(all()[0].missing).toBe(0)
  })

  test('search ignores accents and case', () => {
    book('A', 'Q', { 'a.epub': 5, 'metadata.json': meta({ title: 'Don Quijóte', authors: ['Cervantes, Miguel de'] }) })
    scanLibrary(db, dir)
    const hit = db.prepare('select rowid from books_fts where books_fts match ?').all('quijote')
    expect(hit).toHaveLength(1)
    expect(db.prepare('select rowid from books_fts where books_fts match ?').all('cervantes')).toHaveLength(1)
  })

  test('a file is what its contents say, not what its name says', () => {
    book('2025', 'Disfrazado', { 'libro.pdf': 'PK\u0003\u0004' + 'x'.repeat(50) })
    book('2025', 'Al revés', { 'libro.epub': '%PDF-1.7\n' + 'x'.repeat(50) })
    book('2025', 'Normal', { 'libro.pdf': '%PDF-1.4\n' + 'x'.repeat(50) })
    scanLibrary(db, dir)
    expect(all().map(b => [b.title, b.format])).toEqual([['Al revés', 'pdf'], ['Disfrazado', 'epub'], ['Normal', 'pdf']])
  })

  test('search finds a book by the words of its folder even when its metadata title is damaged', () => {
    book('2023', 'El ladrón de rostros (Inspectora Ane Cestero 3) Ibon Martín', { 'a.epub': 50, 'metadata.json': meta({ title: '(Ane Cestero 03) El ladrÃ³n de rostros', authors: ['MartA\u00adn_ Ibon'] }) })
    scanLibrary(db, dir)
    const hit = (q: string) => db.prepare('select count(*) from books_fts where books_fts match ?').pluck().get(q)
    expect(hit('"ladron" "rostros"')).toBe(1)
    expect(hit('"ibon" "martin"')).toBe(1)
    expect(all()[0]).toMatchObject({ title: 'El ladrón de rostros', series: 'Inspectora Ane Cestero 3' })
    expect(JSON.parse(all()[0].authors)).toEqual(['Ibon Martín'])
  })

  test('a nonexistent books directory scans as empty instead of throwing', () => {
    expect(scanLibrary(db, join(dir, 'nope'))).toEqual({ added: 0, updated: 0, missing: 0 })
  })
})
