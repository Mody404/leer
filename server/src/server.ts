import { mkdirSync } from 'node:fs'
import { join } from 'node:path'
import { buildApp } from './app'
import { openDb } from './db'
import { readAbouts } from './about'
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
  scanSoon(db, BOOKS_DIR, DATA_DIR).then(async r => {
    console.log(`leer: catálogo ${JSON.stringify(r)}`)
    console.log(`leer: resúmenes sacados de los libros: ${await readAbouts(db, BOOKS_DIR, DATA_DIR)}`)
  }).catch(e => { if (db.open) console.error('leer: fallo al leer el catálogo', e) })
})

let stopping = false
function stop() {
  if (stopping) return
  stopping = true
  const end = () => { try { db.close() } catch (e) { console.error(e) } process.exit(0) }
  // Someone downloading a book could keep it waiting until it is killed, with the database open.
  setTimeout(() => app.server.closeAllConnections(), 5000).unref()
  setTimeout(end, 8000).unref()
  app.close().then(end, end)
}
for (const sig of ['SIGTERM', 'SIGINT'] as const) {
  process.on(sig, stop)
}
