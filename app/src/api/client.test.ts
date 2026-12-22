import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { ApiError, getProgress, listBooks, postSessions, putProgress } from './client'
import { login } from './session'

const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } })
let fetchMock: ReturnType<typeof vi.fn>
beforeEach(async () => {
  fetchMock = vi.fn()
  vi.stubGlobal('fetch', fetchMock)
  fetchMock.mockResolvedValueOnce(json(200, { token: 'T', user: { id: 1, username: 'ana', role: 'user' } }))
  await login('ana', 'x')
  fetchMock.mockClear()
})
afterEach(() => vi.unstubAllGlobals())
const POS = { location: 'L', progress: 0.5, updatedAt: 10, finished: false }

test('listBooks builds the query without empty parameters', async () => {
  fetchMock.mockResolvedValue(json(200, { items: [], total: 0, page: 0 }))
  await listBooks({ page: 2, sort: 'author', status: 'in-progress', category: 'Clásicos', q: '' })
  const url = new URL(fetchMock.mock.calls[0][0], 'http://x')
  expect(url.pathname).toBe('/leer/api/books')
  expect(Object.fromEntries(url.searchParams)).toEqual({ page: '2', sort: 'author', status: 'in-progress', category: 'Clásicos' })
})

test('getProgress turns 404 into null', async () => {
  fetchMock.mockResolvedValue(json(404, { message: 'Sin progreso' }))
  expect(await getProgress('b')).toBeNull()
  fetchMock.mockResolvedValue(json(200, POS))
  expect(await getProgress('b')).toEqual(POS)
})

test('putProgress reports a 409 as not ok with the server position', async () => {
  const server = { ...POS, location: 'S', updatedAt: 99 }
  fetchMock.mockResolvedValue(json(409, server))
  expect(await putProgress('b', POS)).toEqual({ ok: false, server })
  fetchMock.mockResolvedValue(json(200, POS))
  expect(await putProgress('b', POS, { keepalive: true })).toEqual({ ok: true })
  const init = fetchMock.mock.calls[1][1]
  expect(init.method).toBe('PUT')
  expect(init.keepalive).toBe(true)
  expect(JSON.parse(init.body)).toEqual(POS)
})

test('other failures throw an ApiError carrying the server message', async () => {
  fetchMock.mockResolvedValue(json(400, { message: 'Datos no válidos' }))
  const err = await postSessions([]).catch(e => e)
  expect(err).toBeInstanceOf(ApiError)
  expect(err.status).toBe(400)
  expect(err.message).toBe('Datos no válidos')
})
