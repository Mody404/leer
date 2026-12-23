import type { FastifyInstance } from 'fastify'
import { z } from 'zod'
import type { AdminUser } from '../../../shared/api'
import type { Ctx } from '../app'
import { checkPassword, createUser, setPassword } from '../auth'
import { HttpError } from '../errors'
import { note } from '../library'
import { readAbouts } from '../about'
import { scanSoon } from '../scan'

const Create = z.object({ username: z.string(), password: z.string(), role: z.enum(['admin', 'user']) })
const Patch = z.object({ active: z.boolean().optional(), password: z.string().optional(), role: z.enum(['admin', 'user']).optional() })
const LAST_ADMIN = 'Tiene que quedar al menos un administrador'

export default function adminRoutes(app: FastifyInstance, { db, auth, booksDir, dataDir }: Ctx) {
  const pre = { preHandler: auth.requireAdmin }
  const LIST = `select u.id, u.username, u.role, u.active, u.created_at, u.last_seen_at,
    (select count(*) from progress p where p.user_id = u.id and p.finished = 1) as finished_count from users u`
  const shape = (r: any): AdminUser => ({
    id: r.id, username: r.username, role: r.role, active: !!r.active, createdAt: r.created_at, lastSeenAt: r.last_seen_at, finishedCount: r.finished_count,
  })
  const one = (id: number) => {
    const row = db.prepare(`${LIST} where u.id = ?`).get(id)
    if (!row) throw new HttpError(404, 'Ese usuario no existe')
    return shape(row)
  }
  const isLastAdmin = (u: AdminUser) =>
    u.role === 'admin' && u.active && (db.prepare("select count(*) from users where role = 'admin' and active = 1").pluck().get() as number) <= 1

  app.get('/admin/users', pre, async () => (db.prepare(`${LIST} order by u.username`).all() as any[]).map(shape))

  app.post('/admin/users', pre, async req => {
    const body = Create.parse(req.body)
    const user = await createUser(db, body)
    note(db, req.user.id, 'Crear usuario', user.username)
    return one(user.id)
  })

  app.patch('/admin/users/:id', pre, async req => {
    const id = Number((req.params as any).id)
    const body = Patch.parse(req.body)
    const user = one(id)
    if ((body.active === false || body.role === 'user') && isLastAdmin(user)) throw new HttpError(400, LAST_ADMIN)
    if (body.password !== undefined) checkPassword(body.password)
    if (body.role) db.prepare('update users set role = ? where id = ?').run(body.role, id)
    if (body.active !== undefined) db.prepare('update users set active = ? where id = ?').run(body.active ? 1 : 0, id)
    if (body.password !== undefined) await setPassword(db, id, body.password)
    if (body.password !== undefined || body.active === false) for (const t of ['sessions', 'codes']) db.prepare(`delete from ${t} where user_id = ?`).run(id)
    if (body.role && body.role !== user.role) note(db, req.user.id, body.role === 'admin' ? 'Hacer administrador' : 'Quitar administración', user.username)
    if (body.active !== undefined && body.active !== user.active) note(db, req.user.id, body.active ? 'Activar usuario' : 'Desactivar usuario', user.username)
    if (body.password !== undefined) note(db, req.user.id, 'Cambiar contraseña', user.username)
    return one(id)
  })

  app.delete('/admin/users/:id', pre, async req => {
    const id = Number((req.params as any).id)
    const user = one(id)
    if (isLastAdmin(user)) throw new HttpError(400, LAST_ADMIN)
    db.prepare('delete from users where id = ?').run(id)
    note(db, req.user.id, 'Borrar usuario', user.username)
    return { ok: true }
  })

  app.post('/admin/rescan', pre, async () => {
    const r = await scanSoon(db, booksDir, dataDir)
    readAbouts(db, booksDir, dataDir).catch(e => { if (db.open) console.error('leer: resúmenes', e) })
    return r
  })
}
