import { beforeEach, expect, test, vi } from 'vitest'
import { db } from '../db/db'
import { adoptRemote, getPosition, listDirty, markSynced, savePosition } from './store'

beforeEach(async () => { await db.positions.clear() })

test('what is saved can be read back and is pending', async () => {
  const saved = await savePosition('b', { location: 'L', progress: 0.3 })
  expect(saved).toMatchObject({ location: 'L', progress: 0.3, finished: false })
  expect(await getPosition('b')).toEqual(saved)
  expect(await listDirty()).toEqual([{ bookId: 'b', position: saved }])
  expect(await getPosition('other')).toBeNull()
})

test('markSynced with the saved timestamp clears pending', async () => {
  const saved = await savePosition('b', { location: 'L', progress: 0.3 })
  await markSynced('b', saved.updatedAt)
  expect(await listDirty()).toEqual([])
  expect(await getPosition('b')).toEqual(saved)
})

test('race: a newer save during the upload stays pending', async () => {
  vi.useFakeTimers({ toFake: ['Date'] })
  vi.setSystemTime(1000)
  const first = await savePosition('b', { location: 'L1', progress: 0.3 })
  vi.setSystemTime(2000)
  const second = await savePosition('b', { location: 'L2', progress: 0.4 })
  await markSynced('b', first.updatedAt)
  expect(await listDirty()).toEqual([{ bookId: 'b', position: second }])
  vi.useRealTimers()
})

test('two saves in the same millisecond still get increasing timestamps', async () => {
  vi.useFakeTimers({ toFake: ['Date'] })
  vi.setSystemTime(5000)
  const a = await savePosition('b', { location: 'L1', progress: 0.3 })
  const b = await savePosition('b', { location: 'L2', progress: 0.4 })
  expect(b.updatedAt).toBeGreaterThan(a.updatedAt)
  vi.useRealTimers()
})

test('adopting the server position replaces local and is not pending', async () => {
  await savePosition('b', { location: 'L', progress: 0.3 })
  const remote = { location: 'R', progress: 0.9, updatedAt: 9_999_999_999_999, finished: true }
  await adoptRemote('b', remote)
  expect(await getPosition('b')).toEqual(remote)
  expect(await listDirty()).toEqual([])
})
