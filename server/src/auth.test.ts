import { beforeEach, describe, expect, test, vi } from 'vitest'
import { tmpdir } from 'node:os'
import type Database from 'better-sqlite3'
import type { FastifyInstance } from 'fastify'
import { openDb } from './db'
import { buildApp } from './app'
import { createUser, ValidationError } from './auth'

let db: Database.Database
let app: FastifyInstance
const API = '/leer/api'

beforeEach(async () => {
  vi.useRealTimers()
  db = openDb(':memory:')
  app = buildApp({ db, booksDir: '/nonexistent', dataDir: tmpdir() })
  await createUser(db, { username: 'ana', password: 'secreto-1', role: 'user' })
  await createUser(db, { username: 'jefa', password: 'secreto-2', role: 'admin' })
})

const login = (username: string, password: string, ip = '1.1.1.1') =>
  app.inject({ method: 'POST', url: `${API}/auth/login`, payload: { username, password }, remoteAddress: ip })
const get = (url: string, token?: string) =>
  app.inject({ method: 'GET', url: API + url, headers: token ? { authorization: `Bearer ${token}` } : {} })
const tokenOf = async (u: string, p: string) => (await login(u, p)).json().token as string

describe('createUser', () => {
  test('rejects bad usernames and short passwords with a Spanish message', async () => {
    await expect(createUser(db, { username: 'a', password: 'secreto-1', role: 'user' })).rejects.toThrow(ValidationError)
    await expect(createUser(db, { username: 'con espacio', password: 'secreto-1', role: 'user' })).rejects.toThrow(ValidationError)
    await expect(createUser(db, { username: 'bien', password: 'corta', role: 'user' })).rejects.toThrow(/8 caracteres/)
  })
  test('rejects a duplicate name ignoring case', async () => {
    await expect(createUser(db, { username: 'ANA', password: 'secreto-1', role: 'user' })).rejects.toThrow(/ya existe/)
  })
  test('does not store the password in clear', () => {
    const row = db.prepare("select pass_hash from users where username = 'ana'").get() as any
    expect(row.pass_hash).toMatch(/^\$argon2id\$/)
  })
})

describe('login and sessions', () => {
  test('correct login returns a token that identifies the user', async () => {
    const res = await login('ana', 'secreto-1')
    expect(res.statusCode).toBe(200)
    expect(res.json().user).toEqual({ id: expect.any(Number), username: 'ana', role: 'user' })
    const me = await get('/me', res.json().token)
    expect(me.json()).toEqual({ id: expect.any(Number), username: 'ana', role: 'user' })
  })

  test('login is case-insensitive on the username', async () => {
    expect((await login('Ana', 'secreto-1')).statusCode).toBe(200)
  })

  test('wrong password and unknown user answer the same 401', async () => {
    const a = await login('ana', 'mala-mala')
    const b = await login('nadie', 'mala-mala')
    expect(a.statusCode).toBe(401)
    expect(b.statusCode).toBe(401)
    expect(a.body).toBe(b.body)
  })

  test('the sixth failed attempt is blocked with 429, even with the right password', async () => {
    for (let i = 0; i < 5; i++) expect((await login('ana', 'mala-mala')).statusCode).toBe(401)
    expect((await login('ana', 'mala-mala')).statusCode).toBe(429)
    expect((await login('ana', 'secreto-1')).statusCode).toBe(429)
  })

  test('the block is per user and address, and lifts after 15 minutes', async () => {
    vi.useFakeTimers({ toFake: ['Date'] })
    for (let i = 0; i < 6; i++) await login('ana', 'mala-mala')
    expect((await login('ana', 'secreto-1', '2.2.2.2')).statusCode).toBe(200)
    expect((await login('jefa', 'secreto-2')).statusCode).toBe(200)
    vi.setSystemTime(Date.now() + 15 * 60_000 + 1000)
    expect((await login('ana', 'secreto-1')).statusCode).toBe(200)
  })

  test('the database never holds the token itself', async () => {
    const token = await tokenOf('ana', 'secreto-1')
    const rows = db.prepare('select token_hash from sessions').all() as any[]
    expect(rows).toHaveLength(1)
    expect(rows[0].token_hash).not.toBe(token)
    expect(JSON.stringify(rows)).not.toContain(token)
  })

  test('no token, a made-up token and an expired token are 401', async () => {
    expect((await get('/me')).statusCode).toBe(401)
    expect((await get('/me', 'inventado')).statusCode).toBe(401)
    const token = await tokenOf('ana', 'secreto-1')
    db.prepare('update sessions set expires_at = ?').run(Date.now() - 1)
    expect((await get('/me', token)).statusCode).toBe(401)
  })

  test('a session lasts 90 days and using it extends it', async () => {
    const token = await tokenOf('ana', 'secreto-1')
    const day = 86_400_000
    const first = (db.prepare('select expires_at e from sessions').get() as any).e
    expect(first).toBeGreaterThan(Date.now() + 89 * day)
    expect(first).toBeLessThanOrEqual(Date.now() + 90 * day)
    db.prepare('update sessions set expires_at = ?').run(Date.now() + 10 * day)
    await get('/me', token)
    expect((db.prepare('select expires_at e from sessions').get() as any).e).toBeGreaterThan(Date.now() + 89 * day)
  })

  test('using a session records last_seen_at', async () => {
    const token = await tokenOf('ana', 'secreto-1')
    await get('/me', token)
    const row = db.prepare("select last_seen_at s from users where username = 'ana'").get() as any
    expect(row.s).toBeGreaterThan(Date.now() - 5000)
  })

  test('a deactivated user cannot log in and their old token stops working', async () => {
    const token = await tokenOf('ana', 'secreto-1')
    db.prepare("update users set active = 0 where username = 'ana'").run()
    expect((await get('/me', token)).statusCode).toBe(401)
    expect((await login('ana', 'secreto-1')).statusCode).toBe(401)
  })

  test('logout ends that session only', async () => {
    const a = await tokenOf('ana', 'secreto-1')
    const b = await tokenOf('ana', 'secreto-1')
    const res = await app.inject({ method: 'POST', url: `${API}/auth/logout`, headers: { authorization: `Bearer ${a}` } })
    expect(res.statusCode).toBe(200)
    expect((await get('/me', a)).statusCode).toBe(401)
    expect((await get('/me', b)).statusCode).toBe(200)
  })
})

describe('changing the password', () => {
  const change = (token: string, current: string, next: string) =>
    app.inject({ method: 'POST', url: `${API}/me/password`, headers: { authorization: `Bearer ${token}` }, payload: { current, next } })

  test('a wrong current password is refused', async () => {
    const token = await tokenOf('ana', 'secreto-1')
    const res = await change(token, 'no-es-esta', 'nueva-clave-1')
    expect(res.statusCode).toBe(400)
    expect((await login('ana', 'secreto-1')).statusCode).toBe(200)
  })

  test('a too-short new password is refused', async () => {
    const token = await tokenOf('ana', 'secreto-1')
    expect((await change(token, 'secreto-1', 'corta')).statusCode).toBe(400)
  })

  test('a correct change keeps this session, closes the others and changes the login', async () => {
    const mine = await tokenOf('ana', 'secreto-1')
    const other = await tokenOf('ana', 'secreto-1')
    expect((await change(mine, 'secreto-1', 'nueva-clave-1')).statusCode).toBe(200)
    expect((await get('/me', mine)).statusCode).toBe(200)
    expect((await get('/me', other)).statusCode).toBe(401)
    expect((await login('ana', 'secreto-1')).statusCode).toBe(401)
    expect((await login('ana', 'nueva-clave-1')).statusCode).toBe(200)
  })
})

test('admin-only routes refuse a normal user with 403 and accept an admin', async () => {
  const user = await tokenOf('ana', 'secreto-1')
  const admin = await tokenOf('jefa', 'secreto-2')
  expect((await get('/admin/users', user)).statusCode).toBe(403)
  expect((await get('/admin/users')).statusCode).toBe(401)
  expect((await get('/admin/users', admin)).statusCode).toBe(200)
})
