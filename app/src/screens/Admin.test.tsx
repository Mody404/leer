import { screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { beforeEach, expect, test, vi } from 'vitest'
import * as client from '../api/client'
import Admin from './Admin'
import { renderAt } from './testkit'

vi.mock('../api/client', async orig => {
  const real = await orig<typeof import('../api/client')>()
  return { ...real, admin: { listUsers: vi.fn(), createUser: vi.fn(), updateUser: vi.fn(), deleteUser: vi.fn(), rescan: vi.fn() } }
})
const api = vi.mocked(client.admin)
const user = (id: number, username: string, o: object = {}) =>
  ({ id, username, role: 'user' as const, active: true, createdAt: 1, lastSeenAt: null, finishedCount: 3, ...o })

beforeEach(() => {
  api.listUsers.mockResolvedValue([user(1, 'jefa', { role: 'admin' }), user(2, 'ana')])
})
const show = () => renderAt('/admin', '/admin', <Admin />)
const row = async (name: string) => (await screen.findByText(name)).closest('li') as HTMLElement

test('lists users with their totals', async () => {
  show()
  const ana = await row('ana')
  expect(within(ana).getByText(/3 libros terminados/)).toBeInTheDocument()
  expect(within(ana).getByText(/Nunca ha entrado/)).toBeInTheDocument()
  expect(within(await row('jefa')).getByText(/Administrador/)).toBeInTheDocument()
})

test('creating a user adds it; a repeated name shows the server message', async () => {
  api.createUser.mockRejectedValueOnce(new client.ApiError(409, 'Ese nombre ya existe'))
  api.createUser.mockResolvedValueOnce(user(3, 'luis', { finishedCount: 0 }))
  show()
  await row('ana')
  await userEvent.click(screen.getByRole('button', { name: 'Nuevo usuario' }))
  await userEvent.type(screen.getByLabelText('Nombre'), 'luis')
  await userEvent.type(screen.getByLabelText('Contraseña'), 'clave-larga-1')
  await userEvent.click(screen.getByRole('button', { name: 'Crear usuario' }))
  expect(await screen.findByText('Ese nombre ya existe')).toBeInTheDocument()
  api.listUsers.mockResolvedValue([user(1, 'jefa', { role: 'admin' }), user(2, 'ana'), user(3, 'luis')])
  await userEvent.click(screen.getByRole('button', { name: 'Crear usuario' }))
  expect(await row('luis')).toBeInTheDocument()
  expect(api.createUser).toHaveBeenLastCalledWith({ username: 'luis', password: 'clave-larga-1', role: 'user' })
})

test('deactivating asks the server and shows the result', async () => {
  api.updateUser.mockResolvedValue(user(2, 'ana', { active: false }))
  show()
  await userEvent.click(within(await row('ana')).getByRole('button', { name: 'Desactivar' }))
  expect(api.updateUser).toHaveBeenCalledWith(2, { active: false })
  expect(await within(await row('ana')).findByRole('button', { name: 'Activar' })).toBeInTheDocument()
})

test('the last-admin refusal is shown as it arrives', async () => {
  api.updateUser.mockRejectedValue(new client.ApiError(400, 'Tiene que quedar al menos un administrador'))
  show()
  await userEvent.click(within(await row('jefa')).getByRole('button', { name: 'Desactivar' }))
  expect(await screen.findByText('Tiene que quedar al menos un administrador')).toBeInTheDocument()
})

test('resetting a password sends the new one', async () => {
  api.updateUser.mockResolvedValue(user(2, 'ana'))
  show()
  await userEvent.click(within(await row('ana')).getByRole('button', { name: 'Restablecer contraseña' }))
  await userEvent.type(screen.getByLabelText('Contraseña nueva para ana'), 'otra-clave-1')
  await userEvent.click(screen.getByRole('button', { name: 'Guardar contraseña' }))
  expect(api.updateUser).toHaveBeenCalledWith(2, { password: 'otra-clave-1' })
  expect(await screen.findByText('Contraseña cambiada')).toBeInTheDocument()
})

test('deleting needs the exact name typed first', async () => {
  api.deleteUser.mockResolvedValue()
  show()
  await userEvent.click(within(await row('ana')).getByRole('button', { name: 'Borrar' }))
  const confirm = screen.getByRole('button', { name: 'Borrar definitivamente' })
  expect(confirm).toBeDisabled()
  await userEvent.type(screen.getByLabelText('Escribe ana para confirmar'), 'an')
  expect(confirm).toBeDisabled()
  await userEvent.type(screen.getByLabelText('Escribe ana para confirmar'), 'a')
  api.listUsers.mockResolvedValue([user(1, 'jefa', { role: 'admin' })])
  await userEvent.click(confirm)
  expect(api.deleteUser).toHaveBeenCalledWith(2)
  await waitFor(() => expect(screen.queryByText('ana')).not.toBeInTheDocument())
})

test('looking for new books reports the three numbers', async () => {
  api.rescan.mockResolvedValue({ added: 4, updated: 1, missing: 2 })
  show()
  await row('ana')
  await userEvent.click(screen.getByRole('button', { name: 'Buscar libros nuevos' }))
  expect(await screen.findByText('4 nuevos, 1 actualizados, 2 que ya no están')).toBeInTheDocument()
})
