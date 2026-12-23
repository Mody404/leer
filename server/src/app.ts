import { createHash } from 'node:crypto'
import { createReadStream, statSync } from 'node:fs'
import { join } from 'node:path'
import { promisify } from 'node:util'
import { gzip } from 'node:zlib'
import cors from '@fastify/cors'
import Fastify, { type FastifyInstance } from 'fastify'
import type Database from 'better-sqlite3'
import { ZodError } from 'zod'
import { makeAuth, type Auth } from './auth'
import { HttpError } from './errors'
import authRoutes from './routes/auth'
import catalogRoutes from './routes/catalog'
import progressRoutes from './routes/progress'
import sessionRoutes from './routes/sessions'
import recapRoutes from './routes/recap'
import adminRoutes from './routes/admin'
import socialRoutes from './routes/social'
import libraryRoutes from './routes/library'
import careRoutes from './routes/care'
import type { Get } from './finder'
import panel from './panel'

const squeeze = promisify(gzip)
/** Shorter than this, it fits in a packet as it is. */
const WORTH_IT = 1024

export interface AppOptions {
  db: Database.Database; booksDir: string; dataDir: string
  /** How to ask the catalogues of the internet, and how long to wait between one book and the next. */
  ask?: { get?: Get; pace?: number; rest?: number }
}
export interface Ctx extends AppOptions { auth: Auth }

export function buildApp(o: AppOptions): FastifyInstance {
  // Only the proxy in front is believed about where a call comes from: the rest of that header is written by whoever calls.
  const app = Fastify({ trustProxy: (_address, hop) => hop === 0, bodyLimit: 1_048_576 })
  const ctx: Ctx = { ...o, auth: makeAuth(o.db) }

  app.setErrorHandler((err: any, _req, reply) => {
    if (err instanceof HttpError) return reply.status(err.status).send({ message: err.message })
    if (err instanceof ZodError) return reply.status(400).send({ message: 'Datos no válidos' })
    if (err.code === 'SQLITE_FULL' || err.code === 'ENOSPC') { console.error(err); return reply.status(507).send({ message: 'No queda espacio en el servidor' }) }
    if (err.statusCode === 413) return reply.status(413).send({ message: 'Es demasiado grande' })
    if (err.statusCode && err.statusCode < 500) return reply.status(err.statusCode).send({ message: 'Petición no válida' })
    app.log.error(err)
    console.error(err)
    return reply.status(500).send({ message: 'Error del servidor' })
  })

  // The apps run from an address of their own inside the phone; no website may use this server.
  app.register(cors, {
    origin: ['https://localhost', 'capacitor://localhost'],
    methods: ['GET', 'HEAD', 'POST', 'PUT', 'PATCH', 'DELETE'],
    allowedHeaders: ['authorization', 'content-type', 'range'],
    exposedHeaders: ['content-length', 'content-range', 'accept-ranges'],
    maxAge: 86400,
  })

  // Lists of books are words over and over: they travel in a fraction. What the device already has is not sent again.
  app.addHook('onSend', async (req, reply, payload) => {
    if (typeof payload !== 'string' || !String(reply.getHeader('content-type') ?? '').startsWith('application/json')) return payload
    if (!reply.hasHeader('cache-control')) reply.header('cache-control', 'private, no-cache')
    if (Buffer.byteLength(payload) < WORTH_IT) return payload
    if (req.method === 'GET' && reply.statusCode === 200) {
      const tag = `W/"${createHash('sha1').update(payload).digest('base64url')}"`
      reply.header('etag', tag)
      if ((req.headers['if-none-match'] ?? '').split(',').some(t => t.trim() === tag)) { reply.status(304).removeHeader('content-type').removeHeader('content-length'); return null }
    }
    const vary = reply.getHeader('vary')
    reply.header('vary', vary ? `${vary}, Accept-Encoding` : 'Accept-Encoding')
    if (!/\bgzip\b(?!\s*;\s*q=0(?:\.0*)?(?:,|\s*$))/.test(String(req.headers['accept-encoding'] ?? ''))) return payload
    reply.header('content-encoding', 'gzip').removeHeader('content-length')
    return squeeze(payload, { level: 5 })
  })

  app.get('/leer/leer.apk', (_req, reply) => {
    const file = join(o.dataDir, 'public', 'leer.apk')
    let size: number
    try { size = statSync(file).size } catch { throw new HttpError(404, 'La app para Android aún no está disponible') }
    return reply
      .header('content-type', 'application/vnd.android.package-archive')
      .header('content-length', size)
      .header('content-disposition', 'attachment; filename="leer.apk"')
      .header('cache-control', 'no-cache')
      .send(createReadStream(file))
  })

  panel(app, ctx)

  app.register(async api => {
    api.get('/health', async () => ({ ok: true }))
    authRoutes(api, ctx)
    catalogRoutes(api, ctx)
    progressRoutes(api, ctx)
    sessionRoutes(api, ctx)
    recapRoutes(api, ctx)
    adminRoutes(api, ctx)
    socialRoutes(api, ctx)
    careRoutes(api, ctx, libraryRoutes(api, ctx))
  }, { prefix: '/leer/api' })

  return app
}
