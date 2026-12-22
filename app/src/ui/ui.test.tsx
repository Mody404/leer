import { render, screen } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { expect, test, vi } from 'vitest'
import { Cover } from './Cover'
import { ProgressBar } from './ProgressBar'
import { TabBar } from './TabBar'

vi.mock('../api/client', () => ({ fetchCoverData: vi.fn().mockRejectedValue(new Error('no cover')) }))

test('the tab bar names its four sections and marks the active one', () => {
  render(<MemoryRouter><TabBar active="library" /></MemoryRouter>)
  for (const name of ['Inicio', 'Biblioteca', 'Descargas', 'Recap']) expect(screen.getByRole('link', { name })).toBeInTheDocument()
  expect(screen.getByRole('link', { name: 'Biblioteca' })).toHaveAttribute('aria-current', 'page')
  expect(screen.getByRole('link', { name: 'Inicio' })).not.toHaveAttribute('aria-current')
})

test('a cover without an image shows the title on a colour that is stable for the book', async () => {
  const { unmount } = render(<Cover bookId="abc" title="Don Quijote" width={100} />)
  const first = await screen.findByText('Don Quijote')
  const color = (first.closest('[role="img"]') as HTMLElement).style.backgroundColor
  expect(color).not.toBe('')
  unmount()
  render(<Cover bookId="abc" title="Don Quijote" width={100} />)
  expect(((await screen.findByText('Don Quijote')).closest('[role="img"]') as HTMLElement).style.backgroundColor).toBe(color)
})

test('the progress bar exposes its value', () => {
  render(<ProgressBar value={0.42} />)
  expect(screen.getByRole('progressbar')).toHaveAttribute('aria-valuenow', '42')
})
