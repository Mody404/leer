import { beforeEach, expect, test, vi } from 'vitest'
import * as client from '../api/client'
import { db } from '../db/db'
import { addBookmark, addHighlight, loadBookmarks, removeBookmark, updateHighlight } from './bookmarks'

vi.mock('../api/client')
vi.mock('../progress/sync', () => ({ scheduleFlush: vi.fn() }))
const api = vi.mocked(client)
const outbox = async () => (await db.outbox.orderBy('createdAt').toArray()).map(o => [o.kind, (o.payload as any).id])

beforeEach(async () => {
  await Promise.all([db.bookmarks.clear(), db.outbox.clear()])
  api.listBookmarks.mockResolvedValue([])
})

test('adding saves it here and queues it for the server', async () => {
  const b = await addBookmark('book', 'cfi-1', 'Capítulo 2')
  expect(b).toMatchObject({ bookId: 'book', location: 'cfi-1', label: 'Capítulo 2' })
  expect(await db.bookmarks.get(b.id)).toEqual(b)
  expect(await outbox()).toEqual([['bookmark-put', b.id]])
})

test('removing one that already reached the server queues the removal', async () => {
  const b = await addBookmark('book', 'cfi-1', 'x')
  await db.outbox.clear() // as if the upload had gone through
  await removeBookmark(b.id)
  expect(await db.bookmarks.get(b.id)).toBeUndefined()
  expect(await outbox()).toEqual([['bookmark-delete', b.id]])
})

test('removing one still waiting to upload cancels both', async () => {
  const b = await addBookmark('book', 'cfi-1', 'x')
  await removeBookmark(b.id)
  expect(await db.bookmarks.count()).toBe(0)
  expect(await outbox()).toEqual([])
})

test('loading merges what other devices added, oldest first, for this book only', async () => {
  const mine = await addBookmark('book', 'cfi-2', 'mío')
  await addBookmark('otro', 'cfi-9', 'de otro libro')
  api.listBookmarks.mockResolvedValue([{ id: 'r1', bookId: 'book', location: 'cfi-1', label: 'remoto', createdAt: 5 }])
  const all = await loadBookmarks('book')
  expect(all.map(b => b.label)).toEqual(['remoto', 'mío'])
  expect(all[1]).toEqual(mine)
})

test('loading does not bring back one whose removal is still waiting to upload', async () => {
  const b = await addBookmark('book', 'cfi-1', 'x')
  await db.outbox.clear()
  await removeBookmark(b.id)
  api.listBookmarks.mockResolvedValue([b])
  expect(await loadBookmarks('book')).toEqual([])
})

test('loading drops ones removed on another device, but keeps ones not uploaded yet', async () => {
  const synced = await addBookmark('book', 'cfi-1', 'ya subido')
  await db.outbox.clear()
  const pending = await addBookmark('book', 'cfi-2', 'pendiente')
  api.listBookmarks.mockResolvedValue([])
  expect((await loadBookmarks('book')).map(b => b.id)).toEqual([pending.id])
  expect(await db.bookmarks.get(synced.id)).toBeUndefined()
})

test('without connection, loading returns what is saved here', async () => {
  const b = await addBookmark('book', 'cfi-1', 'x')
  api.listBookmarks.mockRejectedValue(new TypeError('offline'))
  expect(await loadBookmarks('book')).toEqual([b])
})

test('a highlight keeps its text; changing colour or note uploads the latest version once', async () => {
  const h = await addHighlight('book', { location: 'cfi-r', label: 'Capítulo 2', text: 'La luz', color: 'amarillo' })
  const next = await updateHighlight(h, { note: 'importante', color: 'azul' })
  expect(next).toMatchObject({ id: h.id, text: 'La luz', note: 'importante', color: 'azul' })
  expect(await db.bookmarks.get(h.id)).toEqual(next)
  const queue = await db.outbox.toArray()
  expect(queue).toHaveLength(1)
  expect(queue[0].payload).toEqual(next)
})

test('a server too old to know about highlights does not strip them from this device', async () => {
  const h = await addHighlight('book', { location: 'cfi-r', label: 'x', text: 'La luz', color: 'verde' })
  await db.outbox.clear()
  const { color: _c, text: _t, note: _n, ...plain } = h
  api.listBookmarks.mockResolvedValue([plain])
  expect(await loadBookmarks('book')).toEqual([h])
})

test('an edit still waiting to upload is not undone by the older copy on the server', async () => {
  const h = await addHighlight('book', { location: 'cfi-r', label: 'x', text: 'La luz', color: 'verde' })
  await db.outbox.clear()
  await updateHighlight(h, { note: 'nueva' })
  api.listBookmarks.mockResolvedValue([h])
  expect((await loadBookmarks('book'))[0].note).toBe('nueva')
})
