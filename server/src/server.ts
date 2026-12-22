import { existsSync, mkdirSync } from 'node:fs'
import { join } from 'node:path'
import fastifyStatic from '@fastify/static'
import { buildApp } from './app'
import { openDb } from './db'
import { scanLibrary } from './scan'

const PORT = Number(process.env.PORT ?? 8080)
const BOOKS_DIR = process.env.BOOKS_DIR ?? '/books'
const DATA_DIR = process.env.DATA_DIR ?? '/data'
const STATIC_DIR = process.env.STATIC_DIR

mkdirSync(DATA_DIR, { recursive: true })
const db = openDb(join(DATA_DIR, 'leer.sqlite'))
const app = buildApp({ db, booksDir: BOOKS_DIR, dataDir: DATA_DIR, staticDir: STATIC_DIR })

if (STATIC_DIR && existsSync(STATIC_DIR)) {
  const NO_CACHE = /(index\.html|sw\.js|registerSW\.js|manifest\.webmanifest)$/
  app.register(fastifyStatic, {
    root: STATIC_DIR,
    prefix: '/leer/',
    setHeaders(res: any, path: string) {
      const value = NO_CACHE.test(path) ? 'no-cache' : 'public, max-age=31536000, immutable'
      if (typeof res.setHeader === 'function') res.setHeader('cache-control', value)
      else res.header('cache-control', value)
    },
  })
  app.get('/leer', (_req, reply) => reply.redirect('/leer/'))
}

app.listen({ port: PORT, host: '0.0.0.0' }).then(() => {
  console.log(`leer: escuchando en ${PORT}`)
  // Pick up new books at start; the admin screen can ask for it again.
  setImmediate(() => {
    try {
      const r = scanLibrary(db, BOOKS_DIR)
      console.log(`leer: catálogo ${JSON.stringify(r)}`)
    } catch (e) {
      console.error('leer: fallo al leer el catálogo', e)
    }
  })
})

for (const sig of ['SIGTERM', 'SIGINT'] as const) {
  process.on(sig, () => app.close().then(() => { db.close(); process.exit(0) }))
}
