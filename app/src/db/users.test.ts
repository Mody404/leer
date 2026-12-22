import { beforeEach, expect, test } from 'vitest'
import { getPosition, savePosition } from '../progress/store'
import { addBookmark } from '../reader/bookmarks'
import { db, kvGet, kvSet } from './db'
import { vi } from 'vitest'

vi.mock('../progress/sync', () => ({ scheduleFlush: vi.fn() }))
const signIn = (id: number, username: string) => localStorage.setItem('leer.session', JSON.stringify({ token: `T${id}`, user: { id, username, role: 'user' } }))
const signOut = () => localStorage.removeItem('leer.session')

beforeEach(async () => {
  for (const id of [1, 2]) {
    signIn(id, 'x')
    await Promise.all([db.positions.clear(), db.outbox.clear(), db.bookmarks.clear(), db.kv.clear()])
  }
  await db.files.clear()
  signOut()
})

test('each account on a device has its own positions, queue, bookmarks and settings', async () => {
  signIn(1, 'ana')
  await savePosition('b', { location: 'ANA', progress: 0.4 })
  await addBookmark('b', 'cfi', 'de Ana')
  await kvSet('reader', { theme: 'sepia' })

  signIn(2, 'luis')
  expect(await getPosition('b')).toBeNull()
  expect(await db.outbox.count()).toBe(0)
  expect(await db.bookmarks.count()).toBe(0)
  expect(await kvGet('reader')).toBeUndefined()
  await savePosition('b', { location: 'LUIS', progress: 0.1 })

  signIn(1, 'ana')
  expect(await getPosition('b')).toMatchObject({ location: 'ANA' })
  expect(await db.outbox.count()).toBe(1)
  expect(await db.bookmarks.count()).toBe(1)
  expect(await kvGet('reader')).toEqual({ theme: 'sepia' })
})

test('what is read after the session expires still belongs to whoever was signed in', async () => {
  signIn(1, 'ana')
  await savePosition('b', { location: 'A1', progress: 0.1 })
  signOut() // the server closed the session while she was reading
  await savePosition('b', { location: 'A2', progress: 0.2 })

  signIn(2, 'luis')
  expect(await getPosition('b')).toBeNull()
  signIn(1, 'ana')
  expect(await getPosition('b')).toMatchObject({ location: 'A2' })
})

test('downloaded books stay on the device for whoever signs in', async () => {
  signIn(1, 'ana')
  await db.files.put({ bookId: 'b', format: 'epub', data: new ArrayBuffer(4), sizeBytes: 4, savedAt: 1 })
  signIn(2, 'luis')
  expect(await db.files.count()).toBe(1)
})
