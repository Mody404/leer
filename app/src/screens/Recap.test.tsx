import { screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import * as client from '../api/client'
import Recap from './Recap'
import { book, renderAt } from './testkit'

vi.mock('../api/client')
const api = vi.mocked(client)
const recap = (o: Partial<Awaited<ReturnType<typeof client.getRecap>>> = {}) => ({
  period: 'week' as const, from: '2026-12-14', to: '2026-12-20', seconds: 12_000, daysRead: ['2026-12-14', '2026-12-15'], streakDays: 5,
  booksFinished: [book('q', { title: 'Don Quijote' })], topAuthors: [{ name: 'Cervantes', seconds: 9000 }], topCategories: [{ name: 'Clásicos', seconds: 9000 }], topBook: { id: 'q', title: 'Don Quijote', seconds: 9000 }, ...o,
})
beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'] })
  vi.setSystemTime(new Date(2026, 11, 15, 12))
  api.fetchCoverData.mockRejectedValue(new Error('none'))
  api.getRecap.mockResolvedValue(recap())
})
afterEach(() => vi.useRealTimers())
const show = () => renderAt('/recap', '/recap', <Recap />)

test('shows this week: time, streak, days, finished books and tops', async () => {
  show()
  expect(await screen.findByText('3 h 20 min')).toBeInTheDocument()
  expect(api.getRecap).toHaveBeenCalledWith('week', '2026-12-15')
  expect(screen.getByText('5 días seguidos')).toBeInTheDocument()
  expect(screen.getByText('14–20 dic 2026')).toBeInTheDocument()
  expect(screen.getAllByTestId('day-read')).toHaveLength(2)
  for (const link of screen.getAllByRole('link', { name: /Don Quijote/ })) expect(link).toHaveAttribute('href', '/book/q')
  expect(screen.getByText('Cervantes')).toBeInTheDocument()
  expect(screen.getByText('Clásicos')).toBeInTheDocument()
})

test('a streak of one day is singular, and none is not shown as a streak', async () => {
  api.getRecap.mockResolvedValue(recap({ streakDays: 1 }))
  const first = show()
  expect(await screen.findByText('1 día seguido')).toBeInTheDocument()
  first.unmount()
  api.getRecap.mockResolvedValue(recap({ streakDays: 0 }))
  show()
  await screen.findByText('3 h 20 min')
  expect(screen.queryByText(/seguido/)).not.toBeInTheDocument()
})

test('an empty period says so', async () => {
  api.getRecap.mockResolvedValue(recap({ seconds: 0, daysRead: [], streakDays: 0, booksFinished: [], topAuthors: [], topCategories: [], topBook: null }))
  show()
  expect(await screen.findByText('Aún no has leído en este periodo')).toBeInTheDocument()
})

test('switching to month and going back ask for the right period', async () => {
  show()
  await screen.findByText('3 h 20 min')
  await userEvent.click(screen.getByRole('button', { name: 'Mes' }))
  await waitFor(() => expect(api.getRecap).toHaveBeenLastCalledWith('month', '2026-12-15'))
  await userEvent.click(screen.getByRole('button', { name: 'Periodo anterior' }))
  await waitFor(() => expect(api.getRecap).toHaveBeenLastCalledWith('month', '2026-11-01'))
})

test('you cannot go past the current period, and can come back to it', async () => {
  show()
  await screen.findByText('3 h 20 min')
  expect(screen.getByRole('button', { name: 'Periodo siguiente' })).toBeDisabled()
  await userEvent.click(screen.getByRole('button', { name: 'Periodo anterior' }))
  await waitFor(() => expect(api.getRecap).toHaveBeenLastCalledWith('week', '2026-12-08'))
  expect(screen.getByRole('button', { name: 'Periodo siguiente' })).toBeEnabled()
  await userEvent.click(screen.getByRole('button', { name: 'Periodo siguiente' }))
  await waitFor(() => expect(api.getRecap).toHaveBeenLastCalledWith('week', '2026-12-15'))
  expect(screen.getByRole('button', { name: 'Periodo siguiente' })).toBeDisabled()
})

test('without connection it explains that the recap needs it', async () => {
  api.getRecap.mockRejectedValue(new TypeError('offline'))
  show()
  expect(await screen.findByText('El recap necesita conexión')).toBeInTheDocument()
})

test('names the book with most reading time', async () => {
  show()
  const line = await screen.findByText(/Lo que más has leído/)
  expect(line.closest('div')).toHaveTextContent('Don Quijote')
  expect(line.closest('div')).toHaveTextContent('2 h 30 min')
})
