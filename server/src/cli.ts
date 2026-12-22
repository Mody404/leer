import { join } from 'node:path'
import { createUser } from './auth'
import { backup, openDb } from './db'
import { scanLibrary } from './scan'

const DATA_DIR = process.env.DATA_DIR ?? '/data'
const BOOKS_DIR = process.env.BOOKS_DIR ?? '/books'
const [cmd, arg] = process.argv.slice(2)

async function main() {
  const db = openDb(join(DATA_DIR, 'leer.sqlite'))
  if (cmd === 'create-admin') {
    const password = process.env.LEER_ADMIN_PASS
    if (!arg || !password) throw new Error('Uso: LEER_ADMIN_PASS=… cli create-admin <usuario>')
    const u = await createUser(db, { username: arg, password, role: 'admin' })
    console.log(`Administrador creado: ${u.username}`)
  } else if (cmd === 'scan') {
    console.log(JSON.stringify(scanLibrary(db, BOOKS_DIR, DATA_DIR)))
  } else if (cmd === 'backup') {
    if (!arg) throw new Error('Uso: cli backup <carpeta>')
    console.log(`Copia guardada: ${await backup(db, arg)}`)
  } else {
    throw new Error('Comandos: create-admin <usuario> | scan | backup <carpeta>')
  }
  db.close()
}

main().catch(e => {
  console.error(e.message ?? e)
  process.exit(1)
})
