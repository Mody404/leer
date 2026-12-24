import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { beforeEach, expect, test } from 'vitest'
import { makeKit, type Kit } from './testkit'

let k: Kit
beforeEach(async () => { k = await makeKit() })
const P = '/leer/panel'
const enter = (username: string, password = `clave-de-${username}`, headers: Record<string, string> = { 'x-leer-panel': '1' }) => k.app.inject({ method: 'POST', url: `${P}/session`, payload: { username, password }, headers })
const cookieOf = (res: any) => String(res.headers['set-cookie']).split(';')[0]
const sessions = () => k.db.prepare('select count(*) from sessions').pluck().get()

test('the script can be read by a browser', () => {
  // Nothing compiles it: one name used twice and the page stays blank.
  execFileSync(process.execPath, ['--check', '--input-type=module'], { input: readFileSync(new URL('../panel/panel.js', import.meta.url)), stdio: ['pipe', 'ignore', 'inherit'] })
})

test('the page is served with nothing from outside allowed in it', async () => {
  const page = await k.app.inject({ url: `${P}/` })
  expect(page.statusCode).toBe(200)
  expect(page.headers['content-type']).toContain('text/html')
  expect(page.headers['content-security-policy']).toContain("default-src 'none'")
  expect(page.headers['content-security-policy']).toContain("frame-ancestors 'none'")
  for (const [f, type] of [['panel.js', 'javascript'], ['panel.css', 'text/css']]) {
    const res = await k.app.inject({ url: `${P}/${f}` })
    expect(res.statusCode).toBe(200)
    expect(res.headers['content-type']).toContain(type)
  }
  expect((await k.app.inject({ url: P })).headers.location).toBe('/leer/panel/')
})
test('no other file of the server can be asked for', async () => {
  for (const f of ['../package.json', '..%2fpackage.json', '%2e%2e/package.json', 'nada.js', 'constructor']) expect((await k.app.inject({ url: `${P}/${f}` })).statusCode).toBe(404)
})
test('an administrator comes in with a cookie that no script can read, and is not told the token', async () => {
  const res = await enter('jefa')
  expect(res.statusCode).toBe(200)
  expect(res.json()).toEqual({ user: { id: k.ids.jefa, username: 'jefa', role: 'admin' } })
  const set = String(res.headers['set-cookie'])
  for (const part of ['HttpOnly', 'SameSite=Strict', 'Path=/leer/']) expect(set).toContain(part)
  expect((await k.app.inject({ url: '/leer/api/admin/users', headers: { cookie: cookieOf(res) } })).statusCode).toBe(200)
})
test('behind https the cookie never travels without it', async () => {
  expect(String((await enter('jefa', undefined, { 'x-leer-panel': '1', 'x-forwarded-proto': 'https' })).headers['set-cookie'])).toContain('Secure')
})
test('whoever is not an administrator does not come in, and leaves no session behind', async () => {
  const before = sessions(), res = await enter('ana')
  expect(res.statusCode).toBe(403)
  expect(res.headers['set-cookie']).toBeUndefined()
  expect(sessions()).toBe(before)
  expect((await enter('jefa', 'otra-cosa')).statusCode).toBe(401)
})
test('another website cannot change anything with the cookie', async () => {
  const cookie = cookieOf(await enter('jefa')), url = '/leer/api/admin/users', payload = { username: 'intruso', password: 'clave-intruso', role: 'admin' }
  expect((await k.app.inject({ method: 'POST', url, payload, headers: { cookie } })).statusCode).toBe(401)
  expect((await k.app.inject({ method: 'POST', url, payload, headers: { cookie, 'x-leer-panel': '1' } })).statusCode).toBe(200)
  expect((await enter('jefa', undefined, {})).statusCode).toBe(403)
})
test('leaving closes the session for good', async () => {
  const cookie = cookieOf(await enter('jefa'))
  const out = await k.app.inject({ method: 'DELETE', url: `${P}/session`, headers: { cookie, 'x-leer-panel': '1' } })
  expect(out.statusCode).toBe(200)
  expect(String(out.headers['set-cookie'])).toContain('Max-Age=0')
  expect((await k.app.inject({ url: '/leer/api/admin/users', headers: { cookie } })).statusCode).toBe(401)
})
test('the app goes on with its own way of coming in, whatever the cookie says', async () => {
  const cookie = cookieOf(await enter('jefa'))
  expect((await k.app.inject({ url: '/leer/api/me', headers: { cookie, authorization: `Bearer ${k.tokens.ana}` } })).json().username).toBe('ana')
})
test('its session is told apart in the list of devices', async () => {
  const cookie = cookieOf(await enter('jefa'))
  await k.app.inject({ url: '/leer/api/me', headers: { cookie } })
  expect((await k.req('GET', '/me/devices', k.tokens.jefa)).json().map((d: any) => d.device)).toContain('Panel web')
})
