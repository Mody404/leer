import { screen } from '@testing-library/react'
import { afterEach, expect, test, vi } from 'vitest'
import userEvent from '@testing-library/user-event'
import Login from './Login'
import { renderAt } from './testkit'

afterEach(() => { vi.unstubAllGlobals(); delete (globalThis as any).Capacitor })

test('the password can be shown while typing it, and hidden again', async () => {
  const user = userEvent.setup()
  renderAt('/login', '/login', <Login />)
  const field = await screen.findByLabelText('Contraseña')
  expect(field).toHaveAttribute('type', 'password')
  await user.click(screen.getByRole('button', { name: 'Ver la contraseña' }))
  expect(field).toHaveAttribute('type', 'text')
  await user.click(screen.getByRole('button', { name: 'Ocultar la contraseña' }))
  expect(field).toHaveAttribute('type', 'password')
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
