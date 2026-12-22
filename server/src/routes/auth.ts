import argon2 from 'argon2'
import type { FastifyInstance } from 'fastify'
import { z } from 'zod'
import type { Ctx } from '../app'
import { setPassword } from '../auth'
import { HttpError } from '../errors'

const Login = z.object({ username: z.string().min(1).max(64), password: z.string().min(1).max(200) })
const Change = z.object({ current: z.string().max(200), next: z.string().max(200) })

export default function authRoutes(app: FastifyInstance, { db, auth }: Ctx) {
  app.post('/auth/login', async req => {
    const body = Login.safeParse(req.body)
    if (!body.success) throw new HttpError(401, 'Usuario o contraseña incorrectos')
    return auth.login(body.data.username, body.data.password, req.ip)
  })

  app.post('/auth/logout', { preHandler: auth.requireUser }, async req => {
    db.prepare('delete from sessions where token_hash = ?').run(req.tokenHash)
    return { ok: true }
  })

  app.get('/me', { preHandler: auth.requireUser }, async req => req.user)

  app.post('/me/password', { preHandler: auth.requireUser }, async req => {
    const { current, next } = Change.parse(req.body)
    const row = db.prepare('select pass_hash from users where id = ?').get(req.user.id) as any
    if (!(await argon2.verify(row.pass_hash, current).catch(() => false))) throw new HttpError(400, 'La contraseña actual no es correcta')
    await setPassword(db, req.user.id, next)
    db.prepare('delete from sessions where user_id = ? and token_hash != ?').run(req.user.id, req.tokenHash)
    return { ok: true }
  })
}
