import { beforeEach, describe, expect, test } from 'vitest'
import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { API, makeKit, seedBook, seedProgress, type Kit } from './testkit'

let k: Kit
beforeEach(async () => { k = await makeKit() })
const admin = (method: string, url: string, body?: unknown) => k.req(method, `/admin${url}`, k.tokens.jefa, body)
const loginStatus = async (username: string, password: string) =>
  (await k.app.inject({ method: 'POST', url: `${API}/auth/login`, payload: { username, password } })).statusCode

test('every admin route refuses a normal user', async () => {
  for (const [m, u] of [['GET', '/users'], ['POST', '/users'], ['PATCH', '/users/1'], ['DELETE', '/users/1'], ['POST', '/rescan']]) {
    expect((await k.req(m, `/admin${u}`, k.tokens.ana, {})).statusCode).toBe(403)
    expect((await k.req(m, `/admin${u}`, undefined, {})).statusCode).toBe(401)
  }
})

test('the user list shows totals only: no password hash, no book titles or ids', async () => {
  seedBook(k.db, { id: 'secretbookid', title: 'Título Privado' })
  seedBook(k.db, { id: 'otherbookid', title: 'Otro Privado' })
  seedProgress(k.db, k.ids.ana, 'secretbookid', 1, 5000, true)
  seedProgress(k.db, k.ids.ana, 'otherbookid', 0.4, 6000)
  const res = await admin('GET', '/users')
  const ana = res.json().find((u: any) => u.username === 'ana')
  expect(ana).toEqual({ id: k.ids.ana, username: 'ana', role: 'user', active: true, createdAt: expect.any(Number), lastSeenAt: expect.any(Number), finishedCount: 1 })
  expect(res.body).not.toContain('argon2')
  expect(res.body).not.toContain('Privado')
  expect(res.body).not.toContain('bookid')
})

describe('creating users', () => {
  test('a new user can log in', async () => {
    const res = await admin('POST', '/users', { username: 'nuevo', password: 'clave-nueva-1', role: 'user' })
    expect(res.statusCode).toBe(200)
    expect(res.json()).toMatchObject({ username: 'nuevo', role: 'user', active: true, finishedCount: 0, lastSeenAt: null })
    expect(await loginStatus('nuevo', 'clave-nueva-1')).toBe(200)
  })
  test('a repeated name is 409 and a weak password 400', async () => {
    expect((await admin('POST', '/users', { username: 'Ana', password: 'clave-nueva-1', role: 'user' })).statusCode).toBe(409)
    expect((await admin('POST', '/users', { username: 'otro', password: 'corta', role: 'user' })).statusCode).toBe(400)
    expect((await admin('POST', '/users', { username: 'otro', password: 'clave-nueva-1', role: 'dios' })).statusCode).toBe(400)
  })
})

describe('changing users', () => {
  test('deactivating closes their sessions and blocks login; reactivating restores login', async () => {
    expect((await admin('PATCH', `/users/${k.ids.ana}`, { active: false })).json().active).toBe(false)
    expect((await k.req('GET', '/me', k.tokens.ana)).statusCode).toBe(401)
    expect(await loginStatus('ana', 'clave-de-ana')).toBe(401)
    await admin('PATCH', `/users/${k.ids.ana}`, { active: true })
    expect(await loginStatus('ana', 'clave-de-ana')).toBe(200)
  })

  test('resetting the password closes their sessions and changes the login', async () => {
    await admin('PATCH', `/users/${k.ids.ana}`, { password: 'restablecida-1' })
    expect((await k.req('GET', '/me', k.tokens.ana)).statusCode).toBe(401)
    expect(await loginStatus('ana', 'clave-de-ana')).toBe(401)
    expect(await loginStatus('ana', 'restablecida-1')).toBe(200)
  })

  test('a role can be changed', async () => {
    expect((await admin('PATCH', `/users/${k.ids.ana}`, { role: 'admin' })).json().role).toBe('admin')
    expect((await k.req('GET', '/admin/users', k.tokens.ana)).statusCode).toBe(200)
  })

  test('the last active admin cannot be deactivated, demoted or deleted', async () => {
    const msg = 'Tiene que quedar al menos un administrador'
    for (const res of [
      await admin('PATCH', `/users/${k.ids.jefa}`, { active: false }),
      await admin('PATCH', `/users/${k.ids.jefa}`, { role: 'user' }),
      await admin('DELETE', `/users/${k.ids.jefa}`),
    ]) {
      expect(res.statusCode).toBe(400)
      expect(res.json().message).toBe(msg)
    }
    expect((await admin('GET', '/users')).statusCode).toBe(200)
  })

  test('with a second admin, the first can be demoted', async () => {
    await admin('PATCH', `/users/${k.ids.ana}`, { role: 'admin' })
    expect((await admin('PATCH', `/users/${k.ids.jefa}`, { role: 'user' })).statusCode).toBe(200)
  })

  test('an unknown user is 404 and a weak reset password 400', async () => {
    expect((await admin('PATCH', '/users/9999', { active: false })).statusCode).toBe(404)
    expect((await admin('DELETE', '/users/9999')).statusCode).toBe(404)
    expect((await admin('PATCH', `/users/${k.ids.ana}`, { password: 'corta' })).statusCode).toBe(400)
  })
})

test('deleting a user removes everything of theirs and nothing of others', async () => {
  seedBook(k.db, { id: 'b1', title: 'Uno' })
  for (const who of ['ana', 'luis'] as const) {
    seedProgress(k.db, k.ids[who], 'b1', 0.5, 5000)
    await k.req('PUT', `/bookmarks/m-${who}`, k.tokens[who], { id: `m-${who}`, bookId: 'b1', location: 'l', label: 'x', createdAt: 1 })
    await k.req('PUT', '/settings', k.tokens[who], { a: 1 })
    await k.req('POST', '/sessions', k.tokens[who], [{ id: `s-${who}`, bookId: 'b1', day: '2026-12-15', startedAt: 1000, endedAt: 601_000, seconds: 600, progressFrom: 0, progressTo: 0.1 }])
  }
  expect((await admin('DELETE', `/users/${k.ids.ana}`)).statusCode).toBe(200)
  for (const t of ['progress', 'bookmarks', 'settings', 'reading_sessions', 'sessions']) {
    const rows = k.db.prepare(`select user_id from ${t}`).all() as any[]
    expect(rows.some(r => r.user_id === k.ids.ana), t).toBe(false)
    expect(rows.some(r => r.user_id === k.ids.luis), t).toBe(true)
  }
  expect((await k.req('GET', '/me', k.tokens.ana)).statusCode).toBe(401)
})

test('rescan reports what changed on disk', async () => {
  const p = join(k.booksDir, 'Cat', 'Nuevo')
  mkdirSync(p, { recursive: true })
  writeFileSync(join(p, 'n.epub'), 'contenido')
  expect((await admin('POST', '/rescan')).json()).toEqual({ added: 1, updated: 0, missing: 0 })
  expect((await k.req('GET', '/books', k.tokens.ana)).json().total).toBe(1)
})
