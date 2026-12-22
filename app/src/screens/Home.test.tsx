import { screen } from '@testing-library/react'
import { beforeEach, expect, test, vi } from 'vitest'
import * as client from '../api/client'
import { db } from '../db/db'
import { savePosition } from '../progress/store'
import Home from './Home'
import { book, renderAt } from './testkit'

vi.mock('../api/client')
const api = vi.mocked(client)
beforeEach(async () => {
  await Promise.all([db.kv.clear(), db.positions.clear()])
  api.fetchCoverData.mockRejectedValue(new Error('none'))
})
const show = () => renderAt('/', '/', <Home />)

test('the most recent book is the big card with its percentage and a way to continue', async () => {
  api.getHome.mockResolvedValue({
    continueReading: [book('q', { title: 'Don Quijote', progress: 0.42 }), book('r', { title: 'La Regenta', progress: 0.07 })],
    recentlyAdded: [book('n', { title: 'Niebla' })],
  })
  show()
  expect(await screen.findByRole('heading', { name: 'Seguir leyendo' })).toBeInTheDocument()
  expect(await screen.findByText('42 %')).toBeInTheDocument()
  expect(screen.getByRole('link', { name: /Continuar/ })).toHaveAttribute('href', '/read/q')
  expect(screen.getByRole('heading', { name: 'También en curso' })).toBeInTheDocument()
  expect(screen.getByRole('link', { name: /La Regenta/ })).toHaveAttribute('href', '/book/r')
  expect(screen.getByRole('heading', { name: 'Recién llegados' })).toBeInTheDocument()
  expect(screen.getByRole('link', { name: /Niebla/ })).toHaveAttribute('href', '/book/n')
})

test('a position not yet sent from this device is the one shown', async () => {
  await savePosition('q', { location: 'L', progress: 0.6 })
  api.getHome.mockResolvedValue({ continueReading: [book('q', { progress: 0.42 })], recentlyAdded: [] })
  show()
  expect(await screen.findByText('60 %')).toBeInTheDocument()
  expect(screen.queryByText('42 %')).not.toBeInTheDocument()
})

test('with one book in progress there is no "also reading" section', async () => {
  api.getHome.mockResolvedValue({ continueReading: [book('q', { progress: 0.42 })], recentlyAdded: [] })
  show()
  await screen.findByText('42 %')
  expect(screen.queryByRole('heading', { name: 'También en curso' })).not.toBeInTheDocument()
})

test('with nothing started it invites to the library', async () => {
  api.getHome.mockResolvedValue({ continueReading: [], recentlyAdded: [book('n')] })
  show()
  expect(await screen.findByText('Aún no has empezado ningún libro')).toBeInTheDocument()
  expect(screen.getByRole('link', { name: 'Ir a la biblioteca' })).toHaveAttribute('href', '/library')
})

test('without connection it shows what it had last time', async () => {
  api.getHome.mockResolvedValueOnce({ continueReading: [book('q', { title: 'Don Quijote', progress: 0.42 })], recentlyAdded: [] })
  const first = show()
  await screen.findByText('42 %')
  first.unmount()
  api.getHome.mockRejectedValue(new TypeError('offline'))
  show()
  expect(await screen.findByText('42 %')).toBeInTheDocument()
  expect(screen.getByText(/Sin conexión/)).toBeInTheDocument()
})

test('without connection and nothing saved it says so instead of staying blank', async () => {
  api.getHome.mockRejectedValue(new TypeError('offline'))
  show()
  expect(await screen.findByText(/Sin conexión/)).toBeInTheDocument()
  expect(screen.getByRole('link', { name: /Descargas/ })).toBeInTheDocument()
})
