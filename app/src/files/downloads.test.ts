import { beforeEach, expect, test, vi } from 'vitest'
import { db } from '../db/db'
import * as client from '../api/client'
import { download, DownloadError, getBookBlob, isDownloaded, listDownloads, removeDownload } from './downloads'

vi.mock('../api/client')
const api = vi.mocked(client)
const BOOK = { id: 'b', title: 'Uno', authors: ['A'], category: 'C', format: 'epub' as const, addedAt: 1, sizeBytes: 5 }
const bytes = (n: number) => new Uint8Array(n).fill(7).buffer

beforeEach(async () => {
  await Promise.all([db.files.clear(), db.books.clear(), db.covers.clear()])
  api.getBook.mockResolvedValue(BOOK)
  api.fetchBookData.mockResolvedValue(bytes(5))
  api.fetchCoverData.mockResolvedValue(bytes(3))
})

test('a downloaded book is stored with its details and can be read back', async () => {
  const seen: number[] = []
  api.fetchBookData.mockImplementation(async (_id, onProgress) => { onProgress?.(5, 5); return bytes(5) })
  await download('b', f => seen.push(f))
  expect(await isDownloaded('b')).toBe(true)
  const blob = await getBookBlob('b')
  expect(blob?.size).toBe(5)
  expect(blob?.type).toBe('application/epub+zip')
  expect(await listDownloads()).toEqual([{ book: BOOK, sizeBytes: 5, savedAt: expect.any(Number) }])
  expect(seen.at(-1)).toBe(1)
  expect(await db.covers.get('b')).toBeTruthy()
})

test('a missing cover does not stop the download', async () => {
  api.fetchCoverData.mockRejectedValue(new Error('Sin portada'))
  await download('b')
  expect(await isDownloaded('b')).toBe(true)
})

test('removing a download undoes it', async () => {
  await download('b')
  await removeDownload('b')
  expect(await isDownloaded('b')).toBe(false)
  expect(await getBookBlob('b')).toBeNull()
  expect(await listDownloads()).toEqual([])
})

test('a network failure midway leaves nothing behind', async () => {
  api.fetchBookData.mockRejectedValue(new TypeError('network'))
  const err = await download('b').catch(e => e)
  expect(err).toBeInstanceOf(DownloadError)
  expect(err.code).toBe('network')
  expect(await isDownloaded('b')).toBe(false)
})

test('running out of space is reported as such and leaves nothing behind', async () => {
  vi.spyOn(db.files, 'put').mockRejectedValue(Object.assign(new Error('full'), { name: 'QuotaExceededError' }))
  const err = await download('b').catch(e => e)
  expect(err).toBeInstanceOf(DownloadError)
  expect(err.code).toBe('no-space')
  expect(await isDownloaded('b')).toBe(false)
  expect(await listDownloads()).toEqual([])
})

test('a quota error wrapped by the database layer is still recognised', async () => {
  vi.spyOn(db.files, 'put').mockRejectedValue(Object.assign(new Error('wrapped'), { name: 'AbortError', inner: { name: 'QuotaExceededError' } }))
  expect((await download('b').catch(e => e)).code).toBe('no-space')
})
