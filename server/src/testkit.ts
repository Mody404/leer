// Test-only helpers.
import { crc32, deflateRawSync } from 'node:zlib'
import { mkdtempSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import type Database from 'better-sqlite3'
import type { FastifyInstance, LightMyRequestResponse } from 'fastify'
import { openDb } from './db'
import { buildApp, type AppOptions } from './app'
import { createUser } from './auth'
import { sortKeys } from './order'

export const API = '/leer/api'

export interface Kit {
  db: Database.Database
  app: FastifyInstance
  booksDir: string
  dataDir: string
  tokens: { ana: string; luis: string; jefa: string }
  ids: { ana: number; luis: number; jefa: number }
  req(method: string, url: string, token?: string, payload?: unknown, headers?: Record<string, string>): Promise<LightMyRequestResponse>
}

export async function makeKit(ask?: AppOptions['ask']): Promise<Kit> {
  const db = openDb(':memory:')
  const booksDir = mkdtempSync(join(tmpdir(), 'leer-books-'))
  const dataDir = mkdtempSync(join(tmpdir(), 'leer-data-'))
  const app = buildApp({ db, booksDir, dataDir, ask })
  const tokens: any = {}
  const ids: any = {}
  for (const [username, role] of [['ana', 'user'], ['luis', 'user'], ['jefa', 'admin']] as const) {
    const u = await createUser(db, { username, password: `clave-de-${username}`, role })
    ids[username] = u.id
    const res = await app.inject({ method: 'POST', url: `${API}/auth/login`, payload: { username, password: `clave-de-${username}` } })
    tokens[username] = res.json().token
  }
  const req: Kit['req'] = (method, url, token, payload, headers = {}) =>
    app.inject({
      method: method as any, url: API + url, payload: payload as any,
      headers: { ...(token ? { authorization: `Bearer ${token}` } : {}), ...headers },
    })
  return { db, app, booksDir, dataDir, tokens, ids, req }
}

export interface SeedBook {
  id: string; title: string; authors?: string[]; authorSort?: string; category?: string; series?: string
  format?: 'epub' | 'pdf'; addedAt?: number; missing?: number; path?: string; sizeBytes?: number; hasCover?: number
}

export function seedBook(db: Database.Database, b: SeedBook) {
  const authors = b.authors ?? []
  db.prepare(`insert into books(id, path, category, title, authors, author_sort, series, description, language, year, format, size_bytes, has_cover, added_at, missing, sort_title, sort_author)
    values (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`).run(
    b.id, b.path ?? `${b.category ?? 'General'}/${b.id}/${b.id}.${b.format ?? 'epub'}`, b.category ?? 'General', b.title,
    JSON.stringify(authors), b.authorSort ?? authors.join(' & '), b.series ?? null, null, 'es', null,
    b.format ?? 'epub', b.sizeBytes ?? 1000, b.hasCover ?? 0, b.addedAt ?? 1000, b.missing ?? 0, ...Object.values(sortKeys({ title: b.title, author_sort: b.authorSort ?? authors.join(' & ') })))
  const { rowid } = db.prepare('select rowid from books where id = ?').get(b.id) as any
  db.prepare('insert into books_fts(rowid, title, authors, series) values (?,?,?,?)').run(rowid, b.title, authors.join(' '), b.series ?? '')
}

export function seedProgress(db: Database.Database, userId: number, bookId: string, progress: number, updatedAt: number, finished = false, finishedAt: number | null = null) {
  db.prepare('insert into progress(user_id, book_id, location, progress, updated_at, finished, finished_at) values (?,?,?,?,?,?,?)')
    .run(userId, bookId, 'loc', progress, updatedAt, finished ? 1 : 0, finished ? (finishedAt ?? updatedAt) : null)
}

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
