import { mkdirSync, readdirSync, unlinkSync } from 'node:fs'
import { join } from 'node:path'
import { createUser } from './auth'
import { openDb } from './db'
import { scanLibrary } from './scan'

const DATA_DIR = process.env.DATA_DIR ?? '/data'
const BOOKS_DIR = process.env.BOOKS_DIR ?? '/books'
const KEEP = 14
const [cmd, arg] = process.argv.slice(2)

async function main() {
  const db = openDb(join(DATA_DIR, 'leer.sqlite'))
  if (cmd === 'create-admin') {
    const password = process.env.LEER_ADMIN_PASS
    if (!arg || !password) throw new Error('Uso: LEER_ADMIN_PASS=… cli create-admin <usuario>')
    const u = await createUser(db, { username: arg, password, role: 'admin' })
    console.log(`Administrador creado: ${u.username}`)
  } else if (cmd === 'scan') {
    console.log(JSON.stringify(scanLibrary(db, BOOKS_DIR)))
  } else if (cmd === 'backup') {
    if (!arg) throw new Error('Uso: cli backup <carpeta>')
    mkdirSync(arg, { recursive: true })
    const name = `leer-${new Date().toISOString().slice(0, 10)}.sqlite`
    await db.backup(join(arg, name))
    const old = readdirSync(arg).filter(f => /^leer-\d{4}-\d{2}-\d{2}\.sqlite$/.test(f)).sort().reverse().slice(KEEP)
    for (const f of old) unlinkSync(join(arg, f))
    console.log(`Copia guardada: ${name}`)
  } else {
    throw new Error('Comandos: create-admin <usuario> | scan | backup <carpeta>')
  }
  db.close()
}

main().catch(e => {
  console.error(e.message ?? e)
  process.exit(1)
})
