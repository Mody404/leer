import { mkdirSync } from 'node:fs'
import { join } from 'node:path'
import { buildApp } from './app'
import { openDb } from './db'
import { scanSoon } from './scan'

const PORT = Number(process.env.PORT ?? 8080)
const BOOKS_DIR = process.env.BOOKS_DIR ?? '/books'
const DATA_DIR = process.env.DATA_DIR ?? '/data'

mkdirSync(DATA_DIR, { recursive: true })
const db = openDb(join(DATA_DIR, 'leer.sqlite'))
const app = buildApp({ db, booksDir: BOOKS_DIR, dataDir: DATA_DIR })

app.listen({ port: PORT, host: '0.0.0.0' }).then(() => {
  console.log(`leer: escuchando en ${PORT}`)
  // Pick up new books at start; the admin screen can ask for it again.
  scanSoon(db, BOOKS_DIR, DATA_DIR).then(r => console.log(`leer: catálogo ${JSON.stringify(r)}`), e => { if (db.open) console.error('leer: fallo al leer el catálogo', e) })
})

for (const sig of ['SIGTERM', 'SIGINT'] as const) {
  process.on(sig, () => app.close().then(() => { db.close(); process.exit(0) }))
}
