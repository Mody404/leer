import argon2 from 'argon2'
import type { FastifyInstance } from 'fastify'
import { z } from 'zod'
import type { Device } from '../../../shared/api'
import type { Ctx } from '../app'
import { sessionId, setPassword } from '../auth'
import { HttpError } from '../errors'

/** Goes up when the apps have something new to expect from it. */
export const VERSION = '2.2'

const Login = z.object({ username: z.string().min(1).max(64), password: z.string().min(1).max(200) })
const WithCode = z.object({ code: z.string().min(4).max(40), username: z.string().max(64).optional(), password: z.string().max(200).optional() })
const Change = z.object({ current: z.string().max(200), next: z.string().max(200) })

export default function authRoutes(app: FastifyInstance, { db, auth }: Ctx) {
  app.post('/auth/login', async req => {
    const body = Login.safeParse(req.body)
    if (!body.success) throw new HttpError(401, 'Usuario o contraseña incorrectos')
    return auth.login(body.data.username, body.data.password, req.ip)
  })

  app.post('/auth/code', async req => {
    const body = WithCode.parse(req.body)
    const who = body.username !== undefined && body.password !== undefined ? { username: body.username, password: body.password } : undefined
    return (await auth.useCode(body.code, req.ip, who)) ?? { invited: true }
  })
  app.post('/me/code', { preHandler: auth.requireUser }, async req => auth.makeCode(req.user.id, false))
  app.post('/admin/invites', { preHandler: auth.requireAdmin }, async req => auth.makeCode(req.user.id, true))
  app.get('/me/sessions', { preHandler: auth.requireUser }, async req => ({ others: (db.prepare('select count(*) from sessions where user_id = ? and token_hash <> ? and expires_at > ?').pluck().get(req.user.id, req.tokenHash, Date.now())) }))
  /** Signs out everywhere else. */
  app.delete('/me/sessions', { preHandler: auth.requireUser }, async req => {
    db.prepare('delete from sessions where user_id = ? and token_hash <> ?').run(req.user.id, req.tokenHash)
    db.prepare('delete from codes where user_id = ? and invite = 0').run(req.user.id)
    return { ok: true }
  })

  const sessions = (user: number) => db.prepare('select token_hash, device, created_at, used_at from sessions where user_id = ? and expires_at > ? order by coalesce(used_at, created_at) desc').all(user, Date.now()) as any[]
  app.get('/me/devices', { preHandler: auth.requireUser }, async (req): Promise<Device[]> => sessions(req.user.id).map(s => ({
    id: sessionId(s.token_hash), createdAt: s.created_at, ...(s.used_at ? { usedAt: s.used_at } : {}), ...(s.device ? { device: s.device } : {}), current: s.token_hash === req.tokenHash,
  })))
  app.delete('/me/devices/:id', { preHandler: auth.requireUser }, async req => {
    const s = sessions(req.user.id).find(s => sessionId(s.token_hash) === (req.params as any).id && s.token_hash !== req.tokenHash)
    if (!s) throw new HttpError(404, 'Esa sesión ya no está abierta')
    db.prepare('delete from sessions where token_hash = ?').run(s.token_hash)
    return { ok: true }
  })
  /** For whoever looks into why something fails. Not told to those who have not come in. */
  app.get('/about', { preHandler: auth.requireUser }, async () => ({ version: VERSION, database: db.pragma('user_version', { simple: true }), now: Date.now() }))

  app.post('/auth/logout', { preHandler: auth.requireUser }, async req => {
    db.prepare('delete from sessions where token_hash = ?').run(req.tokenHash)
    return { ok: true }
  })

  app.get('/me', { preHandler: auth.requireUser }, async req => req.user)

  app.post('/me/password', { preHandler: auth.requireUser }, async req => {
    const { current, next } = Change.parse(req.body)
    const took = auth.tryOnce([`cambio|${req.user.id}`, 5])
    const row = db.prepare('select pass_hash from users where id = ?').get(req.user.id) as any
    if (!(await argon2.verify(row.pass_hash, current).catch(() => false))) throw new HttpError(400, 'La contraseña actual no es correcta')
    took.good()
    await setPassword(db, req.user.id, next)
    db.prepare('delete from sessions where user_id = ? and token_hash != ?').run(req.user.id, req.tokenHash)
    db.prepare('delete from codes where user_id = ? and invite = 0').run(req.user.id)
    return { ok: true }
  })
}
