import { beforeEach, describe, expect, it } from 'vitest'
import { makeKit, seedBook, type Kit } from './testkit'

let k: Kit
beforeEach(async () => { k = await makeKit() })
const ask = (over: any = {}) => ({ id: 'r1', kind: 'book', title: 'Orilla norte', authors: ['Marcos Olmo'], ...over })

describe('peticiones', () => {
  it('cada uno ve las suyas y quien administra, todas con su nombre', async () => {
    expect((await k.req('PUT', '/requests/r1', k.tokens.ana, ask())).statusCode).toBe(200)
    await k.req('PUT', '/requests/r2', k.tokens.luis, ask({ id: 'r2', kind: 'series', title: 'Barrio Alto', note: 'Toda' }))
    const mine = (await k.req('GET', '/requests', k.tokens.ana)).json()
    expect(mine).toMatchObject([{ id: 'r1', kind: 'book', title: 'Orilla norte', authors: ['Marcos Olmo'], status: 'pending' }])
    expect(mine[0].username).toBeUndefined()
    expect((await k.req('GET', '/admin/requests', k.tokens.ana)).statusCode).toBe(403)
    expect((await k.req('GET', '/admin/requests', k.tokens.jefa)).json().map((r: any) => [r.id, r.username])).toEqual([['r2', 'luis'], ['r1', 'ana']])
  })
  it('pedir dos veces lo mismo no lo duplica, y nadie toca lo ajeno', async () => {
    await k.req('PUT', '/requests/r1', k.tokens.ana, ask())
    expect((await k.req('PUT', '/requests/r9', k.tokens.ana, ask({ id: 'r9', title: 'ORILLA NORTE' }))).json().id).toBe('r1')
    expect((await k.req('PUT', '/requests/r1', k.tokens.luis, ask())).statusCode).toBe(404)
    await k.req('DELETE', '/requests/r1', k.tokens.luis)
    expect((await k.req('GET', '/requests', k.tokens.ana)).json()).toHaveLength(1)
    await k.req('DELETE', '/requests/r1', k.tokens.ana)
    expect((await k.req('GET', '/requests', k.tokens.ana)).json()).toEqual([])
  })
  it('se da por hecha sola cuando el libro llega', async () => {
    await k.req('PUT', '/requests/r1', k.tokens.ana, ask())
    seedBook(k.db, { id: 'otro', title: 'Orilla norte', authors: ['Otra Persona'] })
    seedBook(k.db, { id: 'parte', title: 'Orilla norte y sur', authors: ['Marcos Olmo'] })
    expect((await k.req('GET', '/requests', k.tokens.ana)).json()[0].status).toBe('pending')
    seedBook(k.db, { id: 'b', title: 'Orilla Norte', authors: ['Olmo, Marcos'] })
    expect((await k.req('GET', '/requests', k.tokens.ana)).json()[0]).toMatchObject({ status: 'done', bookId: 'b' })
  })
  it('quien administra la contesta', async () => {
    await k.req('PUT', '/requests/r1', k.tokens.ana, ask({ kind: 'series' }))
    expect((await k.req('PATCH', '/admin/requests/r1', k.tokens.luis, { status: 'done' })).statusCode).toBe(403)
    expect((await k.req('PATCH', '/admin/requests/nada', k.tokens.jefa, { status: 'done' })).statusCode).toBe(404)
    await k.req('PATCH', '/admin/requests/r1', k.tokens.jefa, { status: 'refused', reply: 'No se encuentra' })
    expect((await k.req('GET', '/requests', k.tokens.ana)).json()[0]).toMatchObject({ status: 'refused', reply: 'No se encuentra' })
  })
  it('hay un tope de pendientes y no vale cualquier portada', async () => {
    expect((await k.req('PUT', '/requests/r1', k.tokens.ana, ask({ cover: 'http://malo.example/x.png' }))).statusCode).toBe(400)
    for (let i = 0; i < 50; i++) await k.req('PUT', `/requests/n${i}`, k.tokens.ana, ask({ id: `n${i}`, title: `Libro ${i}` }))
    expect((await k.req('PUT', '/requests/mas', k.tokens.ana, ask({ id: 'mas' }))).statusCode).toBe(400)
  })
})

describe('lo propio en todos los aparatos', () => {
  it('se guarda por versiones y avisa si otro aparato escribió antes', async () => {
    expect((await k.req('GET', '/own', k.tokens.ana)).json()).toEqual({ version: 0, data: null })
    expect((await k.req('PUT', '/own', k.tokens.ana, { base: 0, data: { lists: [1] } })).json()).toEqual({ version: 1 })
    const late = await k.req('PUT', '/own', k.tokens.ana, { base: 0, data: { lists: [2] } })
    expect(late.statusCode).toBe(409)
    expect(late.json()).toEqual({ version: 1, data: { lists: [1] } })
    expect((await k.req('PUT', '/own', k.tokens.ana, { base: 1, data: { lists: [2] } })).json()).toEqual({ version: 2 })
    expect((await k.req('GET', '/own', k.tokens.luis)).json()).toEqual({ version: 0, data: null })
    expect((await k.req('PUT', '/own', k.tokens.ana, { base: 2, data: [1] })).statusCode).toBe(400)
    expect((await k.req('GET', '/own')).statusCode).toBe(401)
  })
})

describe('recomendar a otra persona', () => {
  it('llega a quien es, con quién la manda', async () => {
    seedBook(k.db, { id: 'b', title: 'Orilla norte', authors: ['Marcos Olmo'] })
    expect((await k.req('GET', '/people', k.tokens.ana)).json()).toEqual([{ id: k.ids.jefa, username: 'jefa' }, { id: k.ids.luis, username: 'luis' }])
    const body = { id: 'x', to: k.ids.luis, bookId: 'b', note: 'Te va a gustar' }
    expect((await k.req('PUT', '/recommendations/x', k.tokens.ana, body)).statusCode).toBe(200)
    expect((await k.req('PUT', '/recommendations/y', k.tokens.ana, { ...body, id: 'y', bookId: 'nada' })).statusCode).toBe(404)
    expect((await k.req('PUT', '/recommendations/y', k.tokens.ana, { ...body, id: 'y', to: 999 })).statusCode).toBe(404)
    expect((await k.req('GET', '/recommendations', k.tokens.ana)).json()).toEqual([])
    expect((await k.req('GET', '/recommendations', k.tokens.luis)).json()).toMatchObject([{ id: 'x', from: 'ana', note: 'Te va a gustar', book: { id: 'b', title: 'Orilla norte' } }])
    await k.req('DELETE', '/recommendations/x', k.tokens.ana)
    expect((await k.req('GET', '/recommendations', k.tokens.luis)).json()).toHaveLength(1)
    await k.req('DELETE', '/recommendations/x', k.tokens.luis)
    expect((await k.req('GET', '/recommendations', k.tokens.luis)).json()).toEqual([])
  })
})
