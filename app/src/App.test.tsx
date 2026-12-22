import { act, render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router-dom'
import { beforeEach, expect, test, vi } from 'vitest'
import * as client from './api/client'
import * as session from './api/session'
import { AppRoutes } from './App'
import { apiError, setSession } from './screens/testkit'

vi.mock('./api/client')
vi.mock('./progress/sync', () => ({ startSync: vi.fn(() => () => {}), scheduleFlush: vi.fn(), flushNow: vi.fn().mockResolvedValue(undefined), openBook: vi.fn() }))
const api = vi.mocked(client)
const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } })

beforeEach(() => {
  api.getHome.mockResolvedValue({ continueReading: [], recentlyAdded: [] })
  api.listBooks.mockResolvedValue({ items: [], total: 0, page: 0 })
  api.getCategories.mockResolvedValue([])
  api.getSettings.mockResolvedValue({})
  vi.mocked(client.admin.listUsers).mockResolvedValue([])
})
const show = (path: string) => render(<MemoryRouter initialEntries={[path]}><AppRoutes /></MemoryRouter>)

test('without a session every address leads to the login', async () => {
  show('/library')
  expect(await screen.findByRole('button', { name: 'Entrar' })).toBeInTheDocument()
  expect(screen.getByLabelText('Usuario')).toBeInTheDocument()
  expect(screen.getByLabelText('Contraseña')).toBeInTheDocument()
})

test('wrong credentials explain themselves and stay on the login', async () => {
  vi.stubGlobal('fetch', vi.fn().mockResolvedValue(json(401, {})))
  show('/')
  await userEvent.type(await screen.findByLabelText('Usuario'), 'ana')
  await userEvent.type(screen.getByLabelText('Contraseña'), 'mala')
  await userEvent.click(screen.getByRole('button', { name: 'Entrar' }))
  expect(await screen.findByText('Usuario o contraseña incorrectos')).toBeInTheDocument()
  vi.unstubAllGlobals()
})

test('too many attempts say when to try again', async () => {
  vi.stubGlobal('fetch', vi.fn().mockResolvedValue(json(429, {})))
  show('/')
  await userEvent.type(await screen.findByLabelText('Usuario'), 'ana')
  await userEvent.type(screen.getByLabelText('Contraseña'), 'mala')
  await userEvent.click(screen.getByRole('button', { name: 'Entrar' }))
  expect(await screen.findByText('Demasiados intentos. Prueba dentro de 15 minutos')).toBeInTheDocument()
  vi.unstubAllGlobals()
})

test('no connection at login is not blamed on the password', async () => {
  vi.stubGlobal('fetch', vi.fn().mockRejectedValue(new TypeError('offline')))
  show('/')
  await userEvent.type(await screen.findByLabelText('Usuario'), 'ana')
  await userEvent.type(screen.getByLabelText('Contraseña'), 'buena')
  await userEvent.click(screen.getByRole('button', { name: 'Entrar' }))
  expect(await screen.findByText(/Sin conexión/)).toBeInTheDocument()
  vi.unstubAllGlobals()
})

test('logging in lands on the address that was asked for', async () => {
  vi.stubGlobal('fetch', vi.fn().mockResolvedValue(json(200, { token: 'T', user: { id: 1, username: 'ana', role: 'user' } })))
  show('/library')
  await userEvent.type(await screen.findByLabelText('Usuario'), 'ana')
  await userEvent.type(screen.getByLabelText('Contraseña'), 'buena')
  await userEvent.click(screen.getByRole('button', { name: 'Entrar' }))
  expect(await screen.findByRole('heading', { name: 'Biblioteca' })).toBeInTheDocument()
  vi.unstubAllGlobals()
})

test('when the session expires anywhere, the login appears and afterwards returns there', async () => {
  setSession()
  show('/library')
  expect(await screen.findByRole('heading', { name: 'Biblioteca' })).toBeInTheDocument()
  vi.stubGlobal('fetch', vi.fn().mockResolvedValueOnce(json(401, {})).mockResolvedValue(json(200, { token: 'T2', user: { id: 1, username: 'ana', role: 'user' } })))
  await act(async () => { await session.apiFetch('/books').catch(() => {}) })
  await userEvent.type(await screen.findByLabelText('Usuario'), 'ana')
  await userEvent.type(screen.getByLabelText('Contraseña'), 'buena')
  await userEvent.click(screen.getByRole('button', { name: 'Entrar' }))
  expect(await screen.findByRole('heading', { name: 'Biblioteca' })).toBeInTheDocument()
  vi.unstubAllGlobals()
})

test('the administration screen is for administrators only', async () => {
  setSession('user')
  const first = show('/admin')
  expect(await screen.findByRole('heading', { name: 'Seguir leyendo' })).toBeInTheDocument()
  first.unmount()
  setSession('admin', 'jefa')
  show('/admin')
  expect(await screen.findByRole('heading', { name: 'Administración' })).toBeInTheDocument()
})

test('the account screen changes the password, links to administration for admins, and logs out', async () => {
  setSession('admin', 'jefa')
  api.changePassword.mockRejectedValueOnce(apiError(400, 'La contraseña actual no es correcta')).mockResolvedValue()
  vi.stubGlobal('fetch', vi.fn().mockResolvedValue(json(200, {})))
  show('/account')
  expect(await screen.findByText('jefa')).toBeInTheDocument()
  expect(screen.getByRole('link', { name: 'Administración' })).toHaveAttribute('href', '/admin')
  await userEvent.type(screen.getByLabelText('Contraseña actual'), 'vieja')
  await userEvent.type(screen.getByLabelText('Contraseña nueva'), 'nueva-clave-1')
  await userEvent.click(screen.getByRole('button', { name: 'Cambiar contraseña' }))
  expect(await screen.findByText('La contraseña actual no es correcta')).toBeInTheDocument()
  await userEvent.click(screen.getByRole('button', { name: 'Cambiar contraseña' }))
  expect(await screen.findByText('Contraseña cambiada')).toBeInTheDocument()
  expect(api.changePassword).toHaveBeenLastCalledWith('vieja', 'nueva-clave-1')
  await userEvent.click(screen.getByRole('button', { name: 'Cerrar sesión' }))
  await waitFor(() => expect(screen.getByRole('button', { name: 'Entrar' })).toBeInTheDocument())
  vi.unstubAllGlobals()
})

test('a normal user sees no link to administration', async () => {
  setSession('user')
  show('/account')
  expect(await screen.findByText('ana')).toBeInTheDocument()
  expect(screen.queryByRole('link', { name: 'Administración' })).not.toBeInTheDocument()
})
