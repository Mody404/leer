// Test-only helpers for screens.
import { render } from '@testing-library/react'
import type { ReactElement } from 'react'
import { MemoryRouter, Route, Routes, useLocation } from 'react-router-dom'
import type { BookDetail, BookSummary } from '../../../shared/api'
import { ApiError } from '../api/client'
import { Toaster } from '../ui/Toast'

export const book = (id: string, o: Partial<BookSummary> = {}): BookSummary =>
  ({ id, title: `Libro ${id}`, authors: ['Autora Uno'], category: 'Novela', format: 'epub', addedAt: 1, ...o })
export const detail = (id: string, o: Partial<BookDetail> = {}): BookDetail => ({ ...book(id), sizeBytes: 1_468_006, ...o })

function Where() {
  const l = useLocation()
  return <output data-testid="where">{l.pathname + l.search}</output>
}

/** Renders one screen at a route; any other address shows where navigation ended up. */
export function renderAt(path: string, pattern: string, element: ReactElement) {
  return render(
    <MemoryRouter initialEntries={[path]}>
      <Routes>
        <Route path={pattern} element={element} />
        <Route path="*" element={<Where />} />
      </Routes>
      <Toaster />
    </MemoryRouter>,
  )
}

export function setSession(role: 'user' | 'admin' = 'user', username = 'ana') {
  localStorage.setItem('leer.session', JSON.stringify({ token: 'T', user: { id: 1, username, role } }))
}

/** An ApiError that works even when the client module is auto-mocked (the mocked constructor sets nothing). */
export function apiError(status: number, message: string): ApiError {
  return Object.assign(Object.create(ApiError.prototype), { status, message })
}
