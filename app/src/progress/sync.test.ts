import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest'
import { db } from '../db/db'
import { AuthError } from '../api/session'
import * as client from '../api/client'
import { getPosition, listDirty, savePosition } from './store'
import { apiError } from '../screens/testkit'
import { flushNow, openBook, scheduleFlush, startSync, _resetSyncForTests } from './sync'

vi.mock('../api/client')
const api = vi.mocked(client)
const remotePos = (updatedAt: number, location = 'R') => ({ location, progress: 0.8, updatedAt, finished: false })

beforeEach(async () => {
  _resetSyncForTests()
  await Promise.all([db.positions.clear(), db.outbox.clear()])
  api.putProgress.mockResolvedValue({ ok: true })
  api.getProgress.mockResolvedValue(null)
  api.postSessions.mockResolvedValue()
  api.putBookmark.mockResolvedValue()
  api.deleteBookmark.mockResolvedValue()
})
afterEach(() => vi.useRealTimers())

describe('sending', () => {
  test('several saves in a row become one upload, 5 s after the last, with the last position', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'Date'] })
    for (const loc of ['A', 'B', 'C']) {
      await savePosition('b', { location: loc, progress: 0.1 })
      scheduleFlush()
      await vi.advanceTimersByTimeAsync(1000)
    }
    await vi.advanceTimersByTimeAsync(3900)
    expect(api.putProgress).not.toHaveBeenCalled()
    await vi.advanceTimersByTimeAsync(200)
    await vi.waitFor(() => expect(api.putProgress).toHaveBeenCalledTimes(1))
    expect(api.putProgress.mock.calls[0][0]).toBe('b')
    expect(api.putProgress.mock.calls[0][1]).toMatchObject({ location: 'C' })
    await vi.waitFor(async () => expect(await listDirty()).toEqual([]))
  })

  test('a network failure keeps it pending and coming back online retries', async () => {
    const stop = startSync()
    await savePosition('b', { location: 'A', progress: 0.1 })
    api.putProgress.mockRejectedValueOnce(new TypeError('offline'))
    await flushNow()
    expect(await listDirty()).toHaveLength(1)
    window.dispatchEvent(new Event('online'))
    await vi.waitFor(async () => expect(await listDirty()).toEqual([]))
    expect(api.putProgress.mock.calls.length).toBeGreaterThanOrEqual(2)
    stop()
  })

  test('a note edited while its earlier version is uploading is sent too', async () => {
    const put = (note: string, createdAt: number) => db.outbox.put({ id: 'bm-put-h', kind: 'bookmark-put', payload: { id: 'h', note }, createdAt })
    await put('primera', 1)
    api.putBookmark.mockImplementationOnce(async () => { await put('segunda', 2) })
    await flushNow()
    expect((await db.outbox.toArray()).map(o => (o.payload as any).note)).toEqual(['segunda'])
    await flushNow()
    expect(await db.outbox.count()).toBe(0)
    expect(api.putBookmark).toHaveBeenLastCalledWith({ id: 'h', note: 'segunda' })
  })

  test('an expired session keeps everything pending and never throws', async () => {
    await savePosition('b', { location: 'A', progress: 0.1 })
    await db.outbox.put({ id: 's1', kind: 'session', payload: { id: 's1' }, createdAt: 1 })
    api.putProgress.mockRejectedValue(new AuthError('expired'))
    api.postSessions.mockRejectedValue(new AuthError('expired'))
    await expect(flushNow()).resolves.toBeUndefined()
    expect(await listDirty()).toHaveLength(1)
    expect(await db.outbox.count()).toBe(1)
    expect(await getPosition('b')).toMatchObject({ location: 'A' })
  })

  test('when the server already has something newer, it is adopted', async () => {
    await savePosition('b', { location: 'A', progress: 0.1 })
    const server = remotePos(Date.now() + 60_000)
    api.putProgress.mockResolvedValueOnce({ ok: false, server })
    await flushNow()
    expect(await getPosition('b')).toEqual(server)
    expect(await listDirty()).toEqual([])
  })

  test('hiding the app sends right away with keepalive', async () => {
    const stop = startSync()
    await flushNow() // let the start-up flush finish first
    await savePosition('b', { location: 'A', progress: 0.1 })
    Object.defineProperty(document, 'visibilityState', { value: 'hidden', configurable: true })
    document.dispatchEvent(new Event('visibilitychange'))
    await vi.waitFor(() => expect(api.putProgress).toHaveBeenCalled())
    expect(api.putProgress.mock.calls.at(-1)![2]).toEqual({ keepalive: true })
    Object.defineProperty(document, 'visibilityState', { value: 'visible', configurable: true })
    stop()
  })

  test('queued reading sessions go up in one batch and leave the queue', async () => {
    await db.outbox.bulkPut([
      { id: 's1', kind: 'session', payload: { id: 's1' }, createdAt: 1 },
      { id: 's2', kind: 'session', payload: { id: 's2' }, createdAt: 2 },
    ])
    await flushNow()
    expect(api.postSessions).toHaveBeenCalledTimes(1)
    expect(api.postSessions.mock.calls[0][0]).toEqual([{ id: 's1' }, { id: 's2' }])
    expect(await db.outbox.count()).toBe(0)
  })

  test('if the batch fails, the sessions stay queued', async () => {
    await db.outbox.bulkPut([
      { id: 's1', kind: 'session', payload: { id: 's1' }, createdAt: 1 },
      { id: 's2', kind: 'session', payload: { id: 's2' }, createdAt: 2 },
    ])
    api.postSessions.mockRejectedValueOnce(new TypeError('offline'))
    await flushNow()
    expect(await db.outbox.count()).toBe(2)
  })

  test('queued bookmark changes are replayed in order', async () => {
    const bm = { id: 'm1', bookId: 'b', location: 'L', label: 'x', createdAt: 1 }
    await db.outbox.bulkPut([
      { id: 'o1', kind: 'bookmark-put', payload: bm, createdAt: 1 },
      { id: 'o2', kind: 'bookmark-delete', payload: { id: 'm1' }, createdAt: 2 },
    ])
    await flushNow()
    expect(api.putBookmark).toHaveBeenCalledWith(bm)
    expect(api.deleteBookmark).toHaveBeenCalledWith('m1')
    expect(api.putBookmark.mock.invocationCallOrder[0]).toBeLessThan(api.deleteBookmark.mock.invocationCallOrder[0])
    expect(await db.outbox.count()).toBe(0)
  })
})

describe('openBook', () => {
  test('a newer position from another device wins: jump, with the previous one kept for undo', async () => {
    const local = await savePosition('b', { location: 'A', progress: 0.1 })
    await db.positions.update('b', { dirty: 0 })
    const remote = remotePos(local.updatedAt + 60_000)
    api.getProgress.mockResolvedValue(remote)
    expect(await openBook('b')).toEqual({ position: remote, jumped: true, previous: local })
    expect(await getPosition('b')).toEqual(remote)
  })

  test('a pending local position that is newer is kept and scheduled, not replaced', async () => {
    const local = await savePosition('b', { location: 'A', progress: 0.5 })
    api.getProgress.mockResolvedValue(remotePos(local.updatedAt - 60_000))
    expect(await openBook('b')).toEqual({ position: local, jumped: false, previous: null })
    expect(await getPosition('b')).toEqual(local)
    expect(await listDirty()).toHaveLength(1)
  })

  test('without network or with an expired session, the local position is used', async () => {
    const local = await savePosition('b', { location: 'A', progress: 0.5 })
    api.getProgress.mockRejectedValueOnce(new TypeError('offline'))
    expect(await openBook('b')).toEqual({ position: local, jumped: false, previous: null })
    api.getProgress.mockRejectedValueOnce(new AuthError('expired'))
    expect(await openBook('b')).toEqual({ position: local, jumped: false, previous: null })
  })

  test('a first open with only a server position starts there without calling it a jump', async () => {
    const remote = remotePos(5000)
    api.getProgress.mockResolvedValue(remote)
    expect(await openBook('b')).toEqual({ position: remote, jumped: false, previous: null })
  })

  test('a never-opened book has no position', async () => {
    expect(await openBook('b')).toEqual({ position: null, jumped: false, previous: null })
  })
})

describe('items the server refuses for good', () => {
  const session = (i: number) => ({ id: `s${i}`, kind: 'session' as const, payload: { id: `s${i}` }, createdAt: i })
  const mark = (id: string, at: number) => ({ id: `bm-put-${id}`, kind: 'bookmark-put' as const, payload: { id, bookId: 'b', location: 'x', label: id, createdAt: at }, createdAt: at })

  test('a refused position is given up and does not hold back other books or the queue', async () => {
    await savePosition('bad', { location: 'A', progress: 0.1 })
    await savePosition('good', { location: 'B', progress: 0.2 })
    await db.outbox.put(session(1))
    api.putProgress.mockImplementation(async id => { if (id === 'bad') throw apiError(400, 'Datos no válidos'); return { ok: true } })
    await flushNow()
    expect(api.putProgress.mock.calls.map(c => c[0]).sort()).toEqual(['bad', 'good'])
    expect(await listDirty()).toEqual([])
    expect(api.postSessions).toHaveBeenCalledTimes(1)
    expect(await db.outbox.count()).toBe(0)
  })

  test('a server error (500) or too-many-requests (429) is not given up: it stays pending', async () => {
    await savePosition('b', { location: 'A', progress: 0.1 })
    api.putProgress.mockRejectedValueOnce(apiError(500, 'Error del servidor'))
    await flushNow()
    expect(await listDirty()).toHaveLength(1)
    api.putProgress.mockRejectedValueOnce(apiError(429, 'Demasiadas'))
    await flushNow()
    expect(await listDirty()).toHaveLength(1)
  })

  test('a long offline spell: sessions go up in batches of at most 200', async () => {
    await db.outbox.bulkPut(Array.from({ length: 450 }, (_, i) => session(i)))
    await flushNow()
    expect(api.postSessions.mock.calls.map(c => c[0].length)).toEqual([200, 200, 50])
    expect(await db.outbox.count()).toBe(0)
  })

  test('a refused batch of sessions is given up and bookmarks still go', async () => {
    await db.outbox.bulkPut([session(1), mark('m1', 2)])
    api.postSessions.mockRejectedValue(apiError(400, 'Datos no válidos'))
    await flushNow()
    expect(api.putBookmark).toHaveBeenCalledTimes(1)
    expect(await db.outbox.count()).toBe(0)
  })

  test('a refused bookmark is given up and the ones after it still go', async () => {
    await db.outbox.bulkPut([mark('m1', 1), mark('m2', 2)])
    api.putBookmark.mockRejectedValueOnce(apiError(400, 'Datos no válidos'))
    await flushNow()
    expect(api.putBookmark.mock.calls.map(c => c[0].id)).toEqual(['m1', 'm2'])
    expect(await db.outbox.count()).toBe(0)
  })

  test('a network failure on a bookmark keeps it and everything after it, in order', async () => {
    await db.outbox.bulkPut([mark('m1', 1), mark('m2', 2)])
    api.putBookmark.mockRejectedValueOnce(new TypeError('offline'))
    await flushNow()
    expect((await db.outbox.orderBy('createdAt').toArray()).map(r => r.id)).toEqual(['bm-put-m1', 'bm-put-m2'])
  })
})

describe('a queued position that lost to another device', () => {
  test('is announced the next time the book is opened, with the old place kept for undo, once', async () => {
    const mine = await savePosition('b', { location: 'A', progress: 0.1 })
    const server = remotePos(Date.now() + 60_000, 'R')
    api.putProgress.mockResolvedValueOnce({ ok: false, server })
    await flushNow()
    api.getProgress.mockResolvedValue(server)
    expect(await openBook('b')).toEqual({ position: server, jumped: true, previous: mine })
    expect(await openBook('b')).toEqual({ position: server, jumped: false, previous: null })
  })

  test('is not announced if it was the same place', async () => {
    await savePosition('b', { location: 'R', progress: 0.8 })
    const server = remotePos(Date.now() + 60_000, 'R')
    api.putProgress.mockResolvedValueOnce({ ok: false, server })
    await flushNow()
    api.getProgress.mockResolvedValue(server)
    expect(await openBook('b')).toMatchObject({ jumped: false, previous: null })
  })

  test('is forgotten if the reader moved on before opening again', async () => {
    await savePosition('b', { location: 'A', progress: 0.1 })
    const server = remotePos(Date.now() + 60_000, 'R')
    api.putProgress.mockResolvedValueOnce({ ok: false, server })
    await flushNow()
    const later = await savePosition('b', { location: 'C', progress: 0.9 })
    api.getProgress.mockResolvedValue(server)
    expect(await openBook('b')).toEqual({ position: later, jumped: false, previous: null })
  })
})

describe('a connection that neither answers nor fails', () => {
  test('opening a book stops waiting after 4 seconds and uses the place saved here', async () => {
    const mine = await savePosition('b', { location: 'A', progress: 0.1 })
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] })
    api.getProgress.mockReturnValue(new Promise(() => {}))
    let result: unknown
    void openBook('b').then(r => { result = r })
    await vi.advanceTimersByTimeAsync(3900)
    expect(result).toBeUndefined()
    await vi.advanceTimersByTimeAsync(200)
    expect(result).toEqual({ position: mine, jumped: false, previous: null })
  })
})
