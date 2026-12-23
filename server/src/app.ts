import { createReadStream, statSync } from 'node:fs'
import { join } from 'node:path'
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

export interface AppOptions { db: Database.Database; booksDir: string; dataDir: string }
export interface Ctx extends AppOptions { auth: Auth }

export function buildApp(o: AppOptions): FastifyInstance {
  // Only the proxy in front is believed about where a call comes from: the rest of that header is written by whoever calls.
  const app = Fastify({ trustProxy: (_address, hop) => hop === 0, bodyLimit: 1_048_576 })
  const ctx: Ctx = { ...o, auth: makeAuth(o.db) }

  app.setErrorHandler((err: any, _req, reply) => {
    if (err instanceof HttpError) return reply.status(err.status).send({ message: err.message })
    if (err instanceof ZodError) return reply.status(400).send({ message: 'Datos no válidos' })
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

  app.register(async api => {
    api.get('/health', async () => ({ ok: true }))
    authRoutes(api, ctx)
    catalogRoutes(api, ctx)
    progressRoutes(api, ctx)
    sessionRoutes(api, ctx)
    recapRoutes(api, ctx)
    adminRoutes(api, ctx)
    socialRoutes(api, ctx)
    libraryRoutes(api, ctx)
  }, { prefix: '/leer/api' })

  return app
}
