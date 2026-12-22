import { screen } from '@testing-library/react'
import { beforeEach, expect, test, vi } from 'vitest'
import * as client from '../api/client'
import { db } from '../db/db'
import Read from './Read'
import { apiError, detail, renderAt, setSession } from './testkit'

vi.mock('../api/client')
const seen: { kind: string; props: any }[] = []
vi.mock('../reader/EpubReader', () => ({ default: (props: any) => { seen.push({ kind: 'epub', props }); return <p>lector epub</p> } }))
vi.mock('../reader/PdfReader', () => ({ default: (props: any) => { seen.push({ kind: 'pdf', props }); return <p>lector pdf</p> } }))
const api = vi.mocked(client)
const bytes = (n: number) => new Uint8Array(n).fill(7).buffer
const show = (id: string) => renderAt(`/read/${id}`, '/read/:id', <Read />)

beforeEach(async () => {
  seen.length = 0
  setSession()
  await Promise.all([db.files.clear(), db.books.clear(), db.kv.clear()])
  api.getSettings.mockResolvedValue({})
  api.putSettings.mockResolvedValue()
})

test('a downloaded book opens from the device without waiting for the server', async () => {
  await db.files.put({ bookId: 'a', format: 'epub', data: bytes(10), sizeBytes: 10, savedAt: 1 })
  await db.books.put({ ...detail('a', { title: 'Uno' }), cachedAt: 1 })
  api.getBook.mockReturnValue(new Promise(() => {})) // a connection that never answers
  show('a')
  expect(await screen.findByText('lector epub')).toBeInTheDocument()
  expect(seen[0].props.book.title).toBe('Uno')
  expect(seen[0].props.file.size).toBe(10)
  expect(api.fetchBookData).not.toHaveBeenCalled()
})

test('a downloaded PDF is handed over as it is stored, without another copy', async () => {
  const data = bytes(12)
  await db.files.put({ bookId: 'p', format: 'pdf', data, sizeBytes: 12, savedAt: 1 })
  await db.books.put({ ...detail('p', { format: 'pdf' }), cachedAt: 1 })
  show('p')
  expect(await screen.findByText('lector pdf')).toBeInTheDocument()
  expect(Object.prototype.toString.call(seen[0].props.source.data)).toBe('[object ArrayBuffer]')
  expect(seen[0].props.source.data.byteLength).toBe(12)
  expect(seen[0].props.source.url).toBeUndefined()
})

test('a PDF that is not downloaded is read in pieces from the server, not fetched whole', async () => {
  api.getBook.mockResolvedValue(detail('p', { format: 'pdf' }))
  show('p')
  expect(await screen.findByText('lector pdf')).toBeInTheDocument()
  expect(seen[0].props.source).toEqual({ url: '/leer/api/books/p/file', headers: { authorization: 'Bearer T' } })
  expect(api.fetchBookData).not.toHaveBeenCalled()
})

test('an epub that is not downloaded is fetched and opened', async () => {
  api.getBook.mockResolvedValue(detail('a'))
  api.fetchBookData.mockResolvedValue(bytes(20))
  show('a')
  expect(await screen.findByText('lector epub')).toBeInTheDocument()
  expect(seen[0].props.file.size).toBe(20)
})

test('a book that does not exist, or cannot be reached, says so with a way back', async () => {
  api.getBook.mockRejectedValue(apiError(404, 'Ese libro no existe'))
  const first = show('x')
  expect(await screen.findByRole('alert')).toHaveTextContent('Ese libro no existe')
  expect(screen.getByRole('link', { name: 'Volver' })).toHaveAttribute('href', '/book/x')
  first.unmount()
  api.getBook.mockRejectedValue(new TypeError('offline'))
  show('y')
  expect(await screen.findByRole('alert')).toHaveTextContent('Este libro no está descargado y no hay conexión')
})
