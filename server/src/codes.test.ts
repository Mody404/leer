import { beforeEach, describe, expect, it, vi } from 'vitest'
import { makeKit, type Kit } from './testkit'

let k: Kit
beforeEach(async () => { k = await makeKit() })
const code = async (token = k.tokens.ana, url = '/me/code') => (await k.req('POST', url, token)).json().code as string
const use = (body: any) => k.req('POST', '/auth/code', undefined, body)

describe('entrar con un código', () => {
  it('abre la sesión de quien lo pidió, una sola vez', async () => {
    const c = await code()
    expect(c).toMatch(/^[0-9A-HJKMNP-TV-Z]{4}-[0-9A-HJKMNP-TV-Z]{4}$/)
    const r = await use({ code: c.toLowerCase().replace('-', ' ') })
    expect(r.json().user).toMatchObject({ username: 'ana', role: 'user' })
    expect((await k.req('GET', '/me', r.json().token)).json().username).toBe('ana')
    expect((await use({ code: c })).statusCode).toBe(401)
    expect(k.db.prepare('select count(*) from codes').pluck().get()).toBe(0)
  })
  it('caduca, y pedir otro anula el anterior', async () => {
    const a = await code(), b = await code()
    expect((await use({ code: a })).statusCode).toBe(401)
    vi.useFakeTimers({ toFake: ['Date'], now: Date.now() + 11 * 60_000 })
    try { expect((await use({ code: b })).statusCode).toBe(401) } finally { vi.useRealTimers() }
  })
  it('a quien prueba al azar se le para', async () => {
    const good = await code()
    for (let i = 0; i < 8; i++) expect((await use({ code: `0000-000${i}` })).statusCode).toBe(401)
    expect((await use({ code: good })).statusCode).toBe(429)
  })
  it('no sirve el de una cuenta desactivada', async () => {
    const c = await code()
    await k.req('PATCH', `/admin/users/${k.ids.ana}`, k.tokens.jefa, { active: false })
    expect((await use({ code: c })).statusCode).toBe(401)
  })
  it('una invitación deja crear una cuenta, sin mandar', async () => {
    expect((await k.req('POST', '/admin/invites', k.tokens.ana)).statusCode).toBe(403)
    const c = await code(k.tokens.jefa, '/admin/invites')
    expect((await use({ code: c })).json()).toEqual({ invited: true })
    expect((await use({ code: c, username: 'ana', password: 'larga-larga' })).statusCode).toBe(409)
    expect((await use({ code: c, username: 'nuria', password: 'corta' })).statusCode).toBe(400)
    const [x, y] = await Promise.all([use({ code: c, username: 'nuria', password: 'larga-larga' }), use({ code: c, username: 'pepa', password: 'larga-larga' })])
    expect([x.statusCode, y.statusCode].sort()).toEqual([200, 401])
    expect((x.statusCode === 200 ? x : y).json().user.role).toBe('user')
    expect(k.db.prepare('select count(*) from users').pluck().get()).toBe(4)
  })
  it('cerrar la sesión en los demás aparatos', async () => {
    const other = (await use({ code: await code() })).json().token
    expect((await k.req('GET', '/me/sessions', k.tokens.ana)).json()).toEqual({ others: 1 })
    await k.req('DELETE', '/me/sessions', k.tokens.ana)
    expect((await k.req('GET', '/me', other)).statusCode).toBe(401)
    expect((await k.req('GET', '/me', k.tokens.ana)).statusCode).toBe(200)
  })
})
