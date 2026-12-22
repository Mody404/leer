import { screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { beforeEach, expect, test, vi } from 'vitest'
import * as client from '../api/client'
import { db } from '../db/db'
import * as downloads from '../files/downloads'
import { getPosition, savePosition } from '../progress/store'
import Book from './Book'
import { apiError, detail, renderAt } from './testkit'

vi.mock('../api/client')
vi.mock('../files/downloads', async orig => {
  const real = await orig<typeof import('../files/downloads')>()
  return { ...real, download: vi.fn(), isDownloaded: vi.fn(), removeDownload: vi.fn() }
})
vi.mock('../progress/sync', () => ({ scheduleFlush: vi.fn() }))
const api = vi.mocked(client)
const dl = vi.mocked(downloads)

beforeEach(async () => {
  await Promise.all([db.positions.clear(), db.books.clear()])
  api.fetchCoverData.mockRejectedValue(new Error('none'))
  api.getBook.mockResolvedValue(detail('b', { title: 'La Regenta', authors: ['Leopoldo Alas'], category: 'Clásicos', description: 'Vetusta.' }))
  dl.isDownloaded.mockResolvedValue(false)
  dl.download.mockResolvedValue()
  dl.removeDownload.mockResolvedValue()
})
const show = () => renderAt('/book/b', '/book/:id', <Book />)

test('a book not started offers to read it and shows its details', async () => {
  show()
  expect(await screen.findByRole('heading', { name: 'La Regenta' })).toBeInTheDocument()
  expect(screen.getByRole('link', { name: 'Leer' })).toHaveAttribute('href', '/read/b')
  expect(screen.getByText('EPUB')).toBeInTheDocument()
  expect(screen.getByText('1,4 MB')).toBeInTheDocument()
  expect(screen.getByText('Vetusta.')).toBeInTheDocument()
  expect(screen.getByRole('link', { name: 'Leopoldo Alas' })).toHaveAttribute('href', '/library?author=Leopoldo%20Alas')
  expect(screen.getByRole('link', { name: 'Clásicos' })).toHaveAttribute('href', '/library?category=Cl%C3%A1sicos')
})

test('a started book offers to continue and shows how far', async () => {
  api.getBook.mockResolvedValue(detail('b', { progress: 0.07 }))
  show()
  expect(await screen.findByRole('link', { name: 'Continuar' })).toBeInTheDocument()
  expect(screen.getByText('7 %')).toBeInTheDocument()
})

test('this device\'s unsent position wins over the server\'s', async () => {
  await savePosition('b', { location: 'L', progress: 0.5 })
  api.getBook.mockResolvedValue(detail('b', { progress: 0.07 }))
  show()
  expect(await screen.findByText('50 %')).toBeInTheDocument()
})

test('marking as finished saves it and offers the opposite', async () => {
  show()
  await userEvent.click(await screen.findByRole('button', { name: 'Marcar como terminado' }))
  expect(await screen.findByRole('button', { name: 'Marcar como no leído' })).toBeInTheDocument()
  expect(await getPosition('b')).toMatchObject({ progress: 1, finished: true })
  await userEvent.click(screen.getByRole('button', { name: 'Marcar como no leído' }))
  await waitFor(async () => expect(await getPosition('b')).toMatchObject({ progress: 0, finished: false }))
  expect(screen.getByRole('link', { name: 'Leer' })).toBeInTheDocument()
})

test('downloading goes from offer to done, and can be removed', async () => {
  show()
  await userEvent.click(await screen.findByRole('button', { name: 'Descargar' }))
  expect(dl.download).toHaveBeenCalledWith('b', expect.any(Function))
  await userEvent.click(await screen.findByRole('button', { name: 'Quitar descarga' }))
  expect(dl.removeDownload).toHaveBeenCalledWith('b')
  expect(await screen.findByRole('button', { name: 'Descargar' })).toBeInTheDocument()
})

test('no space left is explained', async () => {
  dl.download.mockRejectedValue(new downloads.DownloadError('no-space'))
  show()
  await userEvent.click(await screen.findByRole('button', { name: 'Descargar' }))
  expect(await screen.findByText('No queda espacio en el dispositivo')).toBeInTheDocument()
  expect(screen.getByRole('button', { name: 'Descargar' })).toBeInTheDocument()
})

test('a failed download can be retried', async () => {
  dl.download.mockRejectedValueOnce(new downloads.DownloadError('network'))
  show()
  await userEvent.click(await screen.findByRole('button', { name: 'Descargar' }))
  expect(await screen.findByText(/No se ha podido descargar/)).toBeInTheDocument()
  await userEvent.click(screen.getByRole('button', { name: 'Descargar' }))
  expect(await screen.findByRole('button', { name: 'Quitar descarga' })).toBeInTheDocument()
})

test('without connection a downloaded book still shows', async () => {
  await db.books.put({ ...detail('b', { title: 'Guardado' }), cachedAt: 1 })
  dl.isDownloaded.mockResolvedValue(true)
  api.getBook.mockRejectedValue(new TypeError('offline'))
  show()
  expect(await screen.findByRole('heading', { name: 'Guardado' })).toBeInTheDocument()
  expect(screen.getByRole('link', { name: 'Leer' })).toBeInTheDocument()
})

test('without connection and not downloaded, it says so', async () => {
  api.getBook.mockRejectedValue(new TypeError('offline'))
  show()
  expect(await screen.findByText(/Sin conexión/)).toBeInTheDocument()
})

test('a book that no longer exists says so', async () => {
  api.getBook.mockRejectedValue(apiError(404, 'Ese libro no existe'))
  show()
  expect(await screen.findByText('Ese libro no existe')).toBeInTheDocument()
})
