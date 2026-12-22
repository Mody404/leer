import { act, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { beforeEach, expect, test, vi } from 'vitest'
import * as client from '../api/client'
import Library from './Library'
import { book, renderAt } from './testkit'

vi.mock('../api/client')
const api = vi.mocked(client)
const pageOf = (from: number, n: number, total: number, page: number) =>
  ({ items: Array.from({ length: n }, (_, i) => book(`b${from + i}`)), total, page })

beforeEach(() => {
  api.fetchCoverData.mockRejectedValue(new Error('none'))
  api.getCategories.mockResolvedValue([{ name: 'Novela', count: 3 }, { name: 'Ensayo', count: 1 }])
})
const show = (path = '/library') => renderAt(path, '/library', <Library />)
const lastCall = () => api.listBooks.mock.calls.at(-1)![0]

test('loads the first page, then more without repeating, and stops at the total', async () => {
  api.listBooks.mockImplementation(async o => (o.page === 0 ? pageOf(0, 60, 70, 0) : pageOf(60, 10, 70, 1)))
  show()
  expect(await screen.findByRole('link', { name: /Libro b0$/ })).toBeInTheDocument()
  expect(api.listBooks.mock.calls[0][0]).toMatchObject({ page: 0, status: 'all', sort: 'title' })
  expect(screen.getByText('70 libros')).toBeInTheDocument()
  await userEvent.click(screen.getByRole('button', { name: 'Cargar más' }))
  await screen.findByRole('link', { name: /Libro b69$/ })
  expect(lastCall()).toMatchObject({ page: 1 })
  expect(screen.getAllByRole('link', { name: /Libro b/ })).toHaveLength(70)
  expect(screen.queryByRole('button', { name: 'Cargar más' })).not.toBeInTheDocument()
})

test('choosing a reading-status filter starts the list again with that filter', async () => {
  api.listBooks.mockResolvedValue(pageOf(0, 2, 2, 0))
  show()
  await screen.findByRole('link', { name: /Libro b0$/ })
  await userEvent.click(screen.getByRole('button', { name: 'En curso' }))
  await waitFor(() => expect(lastCall()).toMatchObject({ page: 0, status: 'in-progress' }))
  expect(screen.getByRole('button', { name: 'En curso' })).toHaveAttribute('aria-pressed', 'true')
})

test('typing searches on the server after a short pause, and clearing returns to the list', async () => {
  api.listBooks.mockResolvedValue(pageOf(0, 2, 2, 0))
  const user = userEvent.setup()
  show()
  await screen.findByRole('link', { name: /Libro b0$/ })
  api.listBooks.mockClear()
  await user.type(screen.getByRole('searchbox', { name: 'Buscar' }), 'quij')
  await waitFor(() => expect(api.listBooks).toHaveBeenCalled(), { timeout: 1500 })
  expect(api.listBooks).toHaveBeenCalledTimes(1)
  expect(lastCall()).toMatchObject({ q: 'quij', page: 0 })
  await user.clear(screen.getByRole('searchbox', { name: 'Buscar' }))
  await waitFor(() => expect(lastCall().q ?? '').toBe(''), { timeout: 1500 })
})

test('a search with no results says what was searched', async () => {
  api.listBooks.mockResolvedValue({ items: [], total: 0, page: 0 })
  show()
  await userEvent.type(await screen.findByRole('searchbox', { name: 'Buscar' }), 'zzz')
  expect(await screen.findByText('Nada con «zzz»', {}, { timeout: 1500 })).toBeInTheDocument()
})

test('the filter sheet changes the order and the category', async () => {
  api.listBooks.mockResolvedValue(pageOf(0, 2, 2, 0))
  show()
  await screen.findByRole('link', { name: /Libro b0$/ })
  await userEvent.click(screen.getByRole('button', { name: 'Ordenar y filtrar' }))
  await userEvent.click(screen.getByRole('radio', { name: 'Añadidos hace poco' }))
  await waitFor(() => expect(lastCall()).toMatchObject({ sort: 'added', page: 0 }))
  await userEvent.selectOptions(screen.getByRole('combobox', { name: 'Categoría' }), 'Ensayo')
  await waitFor(() => expect(lastCall()).toMatchObject({ category: 'Ensayo', page: 0 }))
})

test('arriving with an author shows it as a removable filter', async () => {
  api.listBooks.mockResolvedValue(pageOf(0, 1, 1, 0))
  show('/library?author=Miguel%20de%20Cervantes')
  await screen.findByRole('link', { name: /Libro b0$/ })
  expect(api.listBooks.mock.calls[0][0]).toMatchObject({ author: 'Miguel de Cervantes' })
  expect(screen.getByText('Miguel de Cervantes')).toBeInTheDocument()
  await userEvent.click(screen.getByRole('button', { name: 'Quitar filtro' }))
  await waitFor(() => expect(lastCall().author).toBeUndefined())
})

test('a slow answer to an old query never overwrites a newer one', async () => {
  let releaseOld!: (v: any) => void
  api.listBooks.mockImplementationOnce(() => new Promise(r => { releaseOld = r }))
  api.listBooks.mockResolvedValue({ items: [book('nuevo', { title: 'Resultado nuevo' })], total: 1, page: 0 })
  show()
  await userEvent.click(await screen.findByRole('button', { name: 'Terminados' }))
  await screen.findByRole('link', { name: /Resultado nuevo/ })
  await act(async () => { releaseOld({ items: [book('viejo', { title: 'Resultado viejo' })], total: 1, page: 0 }) })
  expect(screen.queryByRole('link', { name: /Resultado viejo/ })).not.toBeInTheDocument()
  expect(screen.getByRole('link', { name: /Resultado nuevo/ })).toBeInTheDocument()
})

test('without connection it points to the downloads', async () => {
  api.listBooks.mockRejectedValue(new TypeError('offline'))
  show()
  expect(await screen.findByText(/Sin conexión/)).toBeInTheDocument()
  expect(screen.getByRole('link', { name: /Descargas/ })).toBeInTheDocument()
})
