import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest'
import { getServer, normalizeServer } from './server'
import { apiBase, currentUser, login } from './session'
import { db, storageOwner } from '../db/db'

const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } })
const native = (platform: string) => { (globalThis as any).Capacitor = { isNativePlatform: () => true, getPlatform: () => platform } }
/** A Leer server at each of these addresses; anything else is some other website. */
const servers = (...urls: string[]) => vi.fn(async (url: string) => {
  const base = urls.find(u => url.startsWith(u + '/leer/api/'))
  if (!base) return new Response('<html>', { status: 200 })
  return url.endsWith('/health') ? json(200, { ok: true }) : json(200, { token: 'T@' + base, user: { id: 1, username: 'ana', role: 'user' } })
})
beforeEach(() => native('ios'))
afterEach(() => { vi.unstubAllGlobals(); delete (globalThis as any).Capacitor })

describe('the address people type', () => {
  test('is completed and tidied', () => {
    expect(normalizeServer(' libros.example.org ')).toBe('https://libros.example.org')
    expect(normalizeServer('https://Libros.example.org/leer/#/library')).toBe('https://libros.example.org')
    expect(normalizeServer('casa.example.org:8443')).toBe('https://casa.example.org:8443')
    expect(normalizeServer('http://192.168.1.20:8080')).toBe('http://192.168.1.20:8080')
  })
  test('nonsense is refused', () => {
    for (const bad of ['', '   ', 'hola que tal', 'ftp://x.org', 'javascript:alert(1)', 'https://']) expect(() => normalizeServer(bad), bad).toThrow()
  })
  test('Android cannot reach a server without https, and says so', () => {
    native('android')
    expect(() => normalizeServer('http://192.168.1.20:8080')).toThrow(expect.objectContaining({ code: 'needs-https' }))
  })
})

describe('signing in to a server of your own', () => {
  test('is remembered, and everything is asked of that server', async () => {
    vi.stubGlobal('fetch', servers('https://a.example.org'))
    await login('ana', 'clave', 'a.example.org')
    expect(getServer()).toBe('https://a.example.org')
    expect(apiBase()).toBe('https://a.example.org/leer/api')
  })
  test('an address that is not a Leer server never receives the password', async () => {
    const f = servers('https://a.example.org')
    vi.stubGlobal('fetch', f)
    await login('ana', 'clave', 'a.example.org')
    localStorage.removeItem('leer.session')
    f.mockClear()
    await expect(login('ana', 'clave', 'otra-web.example.org')).rejects.toMatchObject({ code: 'no-server' })
    expect(f.mock.calls.every(c => String(c[0]).endsWith('/health'))).toBe(true)
    expect(currentUser()).toBeNull()
    expect(getServer()).toBe('https://a.example.org')
  })
  test('the same user number on two servers is two people: progress and downloads do not mix', async () => {
    vi.stubGlobal('fetch', servers('https://a.example.org', 'https://b.example.org'))
    await login('ana', 'clave', 'a.example.org')
    const owner = storageOwner()
    await db.positions.put({ bookId: 'x', location: 'L', progress: 0.5, updatedAt: 1, finished: false, dirty: 1 })
    await db.files.put({ bookId: 'x', format: 'epub', data: new ArrayBuffer(1), sizeBytes: 1, savedAt: 1 })
    localStorage.removeItem('leer.session')
    await login('ana', 'clave', 'b.example.org')
    expect(storageOwner()).not.toBe(owner)
    expect(await db.positions.count()).toBe(0)
    expect(await db.files.count()).toBe(0)
    localStorage.removeItem('leer.session')
    await login('ana', 'clave', 'a.example.org')
    expect(await db.positions.count()).toBe(1)
    expect(await db.files.count()).toBe(1)
  })
})

test('in a browser the server is always the one that served the page', () => {
  delete (globalThis as any).Capacitor
  localStorage.setItem('leer.server', 'https://a.example.org')
  expect(apiBase()).toBe('/leer/api')
  expect(storageOwner()).toBe('0')
})
