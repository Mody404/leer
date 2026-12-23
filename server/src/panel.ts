// The web page for running the library. Reading is only in the app.
import { existsSync, readFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import type { FastifyInstance, FastifyReply, FastifyRequest } from 'fastify'
import { z } from 'zod'
import type { Ctx } from './app'
import { hashToken, SESSION_MS } from './auth'
import { HttpError } from './errors'

const here = dirname(fileURLToPath(import.meta.url))
/** Beside the built server, or beside its sources. */
const folder = [join(here, 'panel'), join(here, '..', 'panel')].find(d => existsSync(join(d, 'index.html')))
const FILES = new Map([['', ['index.html', 'text/html']], ['panel.js', ['panel.js', 'text/javascript']], ['panel.css', ['panel.css', 'text/css']], ['icon.svg', ['icon.svg', 'image/svg+xml']]])
const COOKIE = 'leer_panel'
const Login = z.object({ username: z.string().min(1).max(64), password: z.string().min(1).max(200) })

const tokenOf = (req: FastifyRequest) => (req.headers.cookie ?? '').split(';').map(c => c.trim()).find(c => c.startsWith(`${COOKIE}=`))?.slice(COOKIE.length + 1)
/** A page of another site can make the browser send the cookie, but not this header. */
const ours = (req: FastifyRequest) => req.headers['x-leer-panel'] === '1'

export default function panel(app: FastifyInstance, { db, auth }: Ctx) {
  // The cookie stands for the header that the apps send. Everything else about who may do what stays as it is.
  app.addHook('onRequest', async req => {
    if (req.headers.authorization || !req.url.startsWith('/leer/')) return
    const token = tokenOf(req)
    if (!token || (req.method !== 'GET' && req.method !== 'HEAD' && !ours(req))) return
    req.headers.authorization = `Bearer ${token}`
    req.headers['x-leer-device'] = 'Panel web'
  })
  const keep = (req: FastifyRequest, reply: FastifyReply, token: string, seconds: number) =>
    reply.header('set-cookie', `${COOKIE}=${token}; Path=/leer/; HttpOnly; SameSite=Strict; Max-Age=${seconds}${req.protocol === 'https' ? '; Secure' : ''}`).header('cache-control', 'no-store')

  app.post('/leer/panel/session', async (req, reply) => {
    if (!ours(req)) throw new HttpError(403, 'Entra desde la página del panel')
    const body = Login.safeParse(req.body)
    if (!body.success) throw new HttpError(401, 'Usuario o contraseña incorrectos')
    const { token, user } = await auth.login(body.data.username, body.data.password, req.ip)
    if (user.role !== 'admin') {
      db.prepare('delete from sessions where token_hash = ?').run(hashToken(token))
      throw new HttpError(403, 'Esta cuenta no es de administrador. Para leer, usa la app')
    }
    keep(req, reply, token, SESSION_MS / 1000)
    return { user }
  })
  app.delete('/leer/panel/session', async (req, reply) => {
    const token = tokenOf(req)
    if (token && ours(req)) db.prepare('delete from sessions where token_hash = ?').run(hashToken(token))
    keep(req, reply, '', 0)
    return { ok: true }
  })

  const files = new Map(folder ? [...FILES].map(([name, [file, type]]) => [name, { type: `${type}; charset=utf-8`, body: readFileSync(join(folder, file)) }]) : [])
  app.get('/leer/panel', (_req, reply) => reply.redirect('/leer/panel/'))
  app.get('/leer/panel/*', (req, reply) => {
    const f = files.get((req.params as any)['*'])
    if (!f) throw new HttpError(404, 'Esa página no existe')
    return reply.header('content-type', f.type).header('cache-control', 'no-cache')
      .header('content-security-policy', "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' blob:; connect-src 'self'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'")
      .header('x-content-type-options', 'nosniff').header('referrer-policy', 'no-referrer').send(f.body)
  })
}
