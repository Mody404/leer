import { screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { beforeEach, expect, test, vi } from 'vitest'
import * as downloads from '../files/downloads'
import Downloads from './Downloads'
import { detail, renderAt } from './testkit'

vi.mock('../api/client', () => ({ fetchCoverData: vi.fn().mockRejectedValue(new Error('none')) }))
vi.mock('../files/downloads')
const dl = vi.mocked(downloads)
beforeEach(() => { dl.removeDownload.mockResolvedValue() })

test('lists saved books with their size, and removes one', async () => {
  dl.listDownloads.mockResolvedValueOnce([
    { book: detail('a', { title: 'Uno' }), sizeBytes: 1_468_006, savedAt: 2 },
    { book: detail('b', { title: 'Dos' }), sizeBytes: 5_000, savedAt: 1 },
  ]).mockResolvedValue([{ book: detail('b', { title: 'Dos' }), sizeBytes: 5_000, savedAt: 1 }])
  renderAt('/downloads', '/downloads', <Downloads />)
  expect(await screen.findByRole('link', { name: 'Uno' })).toHaveAttribute('href', '/book/a')
  expect(screen.getByText(/Autora Uno · 1,4 MB/)).toBeInTheDocument()
  expect(screen.getByText('1,4 MB en total')).toBeInTheDocument()
  await userEvent.click(screen.getByRole('button', { name: 'Quitar la descarga de Uno' }))
  expect(dl.removeDownload).toHaveBeenCalledWith('a')
  expect(await screen.findByRole('link', { name: 'Dos' })).toBeInTheDocument()
  await waitFor(() => expect(screen.queryByRole('link', { name: 'Uno' })).not.toBeInTheDocument())
})

test('says so when there is nothing saved', async () => {
  dl.listDownloads.mockResolvedValue([])
  renderAt('/downloads', '/downloads', <Downloads />)
  expect(await screen.findByText('Aún no has descargado ningún libro')).toBeInTheDocument()
})
