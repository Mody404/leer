import { describe, expect, test } from 'vitest'
import { mkdtempSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { openDb } from './db'
import { buildApp } from './app'

const TABLES = ['users', 'sessions', 'books', 'books_fts', 'progress', 'bookmarks', 'reading_sessions', 'settings']

describe('openDb', () => {
  test('creates the eight tables', () => {
    const db = openDb(':memory:')
    const names = db.prepare("select name from sqlite_master where type in ('table')").all().map((r: any) => r.name)
    for (const t of TABLES) expect(names).toContain(t)
  })

  test('opening the same file twice does not re-run migrations', () => {
    const file = join(mkdtempSync(join(tmpdir(), 'leer-')), 'db.sqlite')
    const a = openDb(file)
    a.prepare("insert into users(username, pass_hash, role, active, created_at) values ('ana','x','user',1,1)").run()
    a.close()
    const b = openDb(file)
    expect(b.prepare('select count(*) c from users').get()).toEqual({ c: 1 })
    expect(b.pragma('user_version', { simple: true })).toBe(7)
  })

  test('deleting a user deletes their sessions', () => {
    const db = openDb(':memory:')
    const { lastInsertRowid: id } = db.prepare("insert into users(username, pass_hash, role, active, created_at) values ('ana','x','user',1,1)").run()
    db.prepare('insert into sessions(token_hash, user_id, created_at, expires_at) values (?,?,1,2)').run('h', id)
    db.prepare('delete from users where id = ?').run(id)
    expect(db.prepare('select count(*) c from sessions').get()).toEqual({ c: 0 })
  })

  test('usernames are unique ignoring case', () => {
    const db = openDb(':memory:')
    const ins = db.prepare("insert into users(username, pass_hash, role, active, created_at) values (?,'x','user',1,1)")
    ins.run('Ana')
    expect(() => ins.run('ana')).toThrow()
  })
})

test('GET /leer/api/health answers ok', async () => {
  const app = buildApp({ db: openDb(':memory:'), booksDir: '/nonexistent', dataDir: tmpdir() })
  const res = await app.inject({ method: 'GET', url: '/leer/api/health' })
  expect(res.statusCode).toBe(200)
  expect(res.json()).toEqual({ ok: true })
})
