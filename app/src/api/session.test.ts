import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest'
import { apiFetch, AuthError, currentUser, login, logout, onSessionChange } from './session'
import { db } from '../db/db'

const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } })
let fetchMock: ReturnType<typeof vi.fn>
beforeEach(() => { fetchMock = vi.fn(); vi.stubGlobal('fetch', fetchMock) })
afterEach(() => vi.unstubAllGlobals())
const USER = { id: 1, username: 'ana', role: 'user' }

describe('login', () => {
  test('stores the token and the user', async () => {
    fetchMock.mockResolvedValue(json(200, { token: 'T1', user: USER }))
    expect(await login('ana', 'clave')).toEqual(USER)
    expect(currentUser()).toEqual(USER)
    const [url, init] = fetchMock.mock.calls[0]
    expect(url).toBe('/leer/api/auth/login')
    expect(JSON.parse(init.body)).toEqual({ username: 'ana', password: 'clave' })
  })
  test('401 is bad credentials and 429 is too many attempts', async () => {
    fetchMock.mockResolvedValueOnce(json(401, {}))
    await expect(login('ana', 'x')).rejects.toMatchObject({ code: 'bad-credentials' })
    fetchMock.mockResolvedValueOnce(json(429, {}))
    await expect(login('ana', 'x')).rejects.toMatchObject({ code: 'too-many' })
    expect(currentUser()).toBeNull()
  })
})

describe('apiFetch', () => {
  beforeEach(async () => {
    fetchMock.mockResolvedValueOnce(json(200, { token: 'T1', user: USER }))
    await login('ana', 'clave')
  })
  test('sends the bearer token under the api base', async () => {
    fetchMock.mockResolvedValue(json(200, {}))
    await apiFetch('/books')
    const [url, init] = fetchMock.mock.calls[1]
    expect(url).toBe('/leer/api/books')
    expect(new Headers(init.headers).get('authorization')).toBe('Bearer T1')
  })
  test('a 401 ends the session, tells listeners and throws expired, without touching saved data', async () => {
    await db.positions.put({ bookId: 'b', location: 'L', progress: 0.5, updatedAt: 1, finished: false, dirty: 1 })
    const seen: unknown[] = []
    const off = onSessionChange(u => seen.push(u))
    fetchMock.mockResolvedValue(json(401, {}))
    await expect(apiFetch('/books')).rejects.toBeInstanceOf(AuthError)
    await expect(apiFetch('/books')).rejects.toMatchObject({ code: 'expired' })
    expect(currentUser()).toBeNull()
    expect(seen).toEqual([null])
    expect(await db.positions.count()).toBe(1)
    off()
  })
  test('without a session it throws expired and makes no request', async () => {
    fetchMock.mockResolvedValue(json(200, {}))
    await logout()
    fetchMock.mockClear()
    await expect(apiFetch('/books')).rejects.toMatchObject({ code: 'expired' })
    expect(fetchMock).not.toHaveBeenCalled()
  })
  test('logout forgets the session even if the server cannot be reached, and keeps saved data', async () => {
    await db.positions.put({ bookId: 'b', location: 'L', progress: 0.5, updatedAt: 1, finished: false, dirty: 1 })
    fetchMock.mockRejectedValue(new TypeError('offline'))
    await logout()
    expect(currentUser()).toBeNull()
    expect(await db.positions.count()).toBe(1)
  })
})
