import { screen, waitFor } from '@testing-library/react'
import { afterEach, expect, test, vi } from 'vitest'
import userEvent from '@testing-library/user-event'
import Login from './Login'
import { renderAt } from './testkit'

const asAndroid = () => vi.spyOn(navigator, 'userAgent', 'get').mockReturnValue('Mozilla/5.0 (Linux; Android 14; Pixel 8) Chrome/130 Mobile')
afterEach(() => { vi.unstubAllGlobals(); delete (globalThis as any).Capacitor })

test('on an Android browser, offers the Android app when the server has it', async () => {
  asAndroid()
  const fetchMock = vi.fn().mockResolvedValue(new Response(null, { status: 200 }))
  vi.stubGlobal('fetch', fetchMock)
  renderAt('/login', '/login', <Login />)
  expect(await screen.findByRole('link', { name: 'Instalar la app para Android' })).toHaveAttribute('href', '/leer/leer.apk')
  expect(fetchMock).toHaveBeenCalledWith('/leer/leer.apk', { method: 'HEAD' })
})

test('does not offer it when the server has no installer', async () => {
  asAndroid()
  const fetchMock = vi.fn().mockResolvedValue(new Response(null, { status: 404 }))
  vi.stubGlobal('fetch', fetchMock)
  renderAt('/login', '/login', <Login />)
  await waitFor(() => expect(fetchMock).toHaveBeenCalled())
  expect(screen.queryByRole('link', { name: 'Instalar la app para Android' })).not.toBeInTheDocument()
})

test('does not ask or offer on other devices, nor inside the Android app itself', async () => {
  const fetchMock = vi.fn().mockResolvedValue(new Response(null, { status: 200 }))
  vi.stubGlobal('fetch', fetchMock)
  const first = renderAt('/login', '/login', <Login />)
  await screen.findByRole('button', { name: 'Entrar' })
  expect(fetchMock).not.toHaveBeenCalled()
  first.unmount()
  asAndroid()
  ;(globalThis as any).Capacitor = { isNativePlatform: () => true }
  renderAt('/login', '/login', <Login />)
  await screen.findByRole('button', { name: 'Entrar' })
  expect(fetchMock).not.toHaveBeenCalled()
  expect(screen.queryByRole('link', { name: 'Instalar la app para Android' })).not.toBeInTheDocument()
})

test('the installed app asks which server to use, remembers it, and explains a wrong address', async () => {
  const user = userEvent.setup()
  ;(globalThis as any).Capacitor = { isNativePlatform: () => true, getPlatform: () => 'ios' }
  localStorage.setItem('leer.server', 'https://a.example.org')
  vi.stubGlobal('fetch', vi.fn(async () => { throw new TypeError('unreachable') }))
  renderAt('/login', '/login', <Login />)
  const field = await screen.findByLabelText('Servidor')
  expect(field).toHaveValue('https://a.example.org')
  await user.type(screen.getByLabelText('Usuario'), 'ana')
  await user.type(screen.getByLabelText('Contraseña'), 'clave')
  await user.click(screen.getByRole('button', { name: 'Entrar' }))
  expect(await screen.findByRole('alert')).toHaveTextContent('No se encuentra un servidor de Leer en esa dirección')
})

test('a browser does not ask for a server', async () => {
  renderAt('/login', '/login', <Login />)
  await screen.findByRole('button', { name: 'Entrar' })
  expect(screen.queryByLabelText('Servidor')).not.toBeInTheDocument()
})
