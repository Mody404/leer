import { createHash, randomBytes } from 'node:crypto'
import argon2 from 'argon2'
import type Database from 'better-sqlite3'
import type { FastifyReply, FastifyRequest } from 'fastify'
import type { Role, User } from '../../shared/api'
import { HttpError, ValidationError } from './errors'

export { ValidationError }

const DAY = 86_400_000
export const SESSION_MS = 90 * DAY
const WINDOW_MS = 15 * 60_000
const MAX_FAILS = 5
export const BAD_LOGIN = 'Usuario o contraseña incorrectos'

declare module 'fastify' {
  interface FastifyRequest { user: User; tokenHash: string }
}

export const hashToken = (token: string) => createHash('sha256').update(token).digest('hex')

export function checkPassword(password: unknown): asserts password is string {
  if (typeof password !== 'string' || password.length < 8) throw new ValidationError('La contraseña debe tener al menos 8 caracteres')
  if (password.length > 200) throw new ValidationError('La contraseña es demasiado larga')
}

export function checkUsername(username: unknown): asserts username is string {
  if (typeof username !== 'string' || !/^[a-zA-Z0-9._-]{3,32}$/.test(username)) {
    throw new ValidationError('El nombre debe tener entre 3 y 32 caracteres: letras, números, punto, guion o guion bajo')
  }
}

export async function createUser(db: Database.Database, o: { username: string; password: string; role: Role }): Promise<User> {
  checkUsername(o.username)
  checkPassword(o.password)
  if (o.role !== 'admin' && o.role !== 'user') throw new ValidationError('Rol no válido')
  if (db.prepare('select 1 from users where username = ?').get(o.username)) throw new HttpError(409, 'Ese nombre ya existe')
  const hash = await argon2.hash(o.password, { type: argon2.argon2id })
  const { lastInsertRowid } = db.prepare('insert into users(username, pass_hash, role, active, created_at) values (?,?,?,1,?)')
    .run(o.username, hash, o.role, Date.now())
  return { id: Number(lastInsertRowid), username: o.username, role: o.role }
}

export async function setPassword(db: Database.Database, userId: number, password: string) {
  checkPassword(password)
  const hash = await argon2.hash(password, { type: argon2.argon2id })
  db.prepare('update users set pass_hash = ? where id = ?').run(hash, userId)
}

export function makeAuth(db: Database.Database) {
  const fails = new Map<string, number[]>()
  let dummyHash: Promise<string> | null = null

  const recentFails = (key: string) => {
    const list = (fails.get(key) ?? []).filter(t => t > Date.now() - WINDOW_MS)
    if (list.length) fails.set(key, list); else fails.delete(key)
    return list
  }

  async function login(username: string, password: string, ip: string): Promise<{ token: string; user: User }> {
    const key = `${username.toLowerCase()}|${ip}`
    if (recentFails(key).length >= MAX_FAILS) throw new HttpError(429, 'Demasiados intentos. Prueba dentro de 15 minutos')
    const row = db.prepare('select * from users where username = ? and active = 1').get(username) as any
    // Verify against a throwaway hash when the user does not exist, so both cases take as long.
    dummyHash ??= argon2.hash('no-user-has-this-password', { type: argon2.argon2id })
    const ok = await argon2.verify(row ? row.pass_hash : await dummyHash, password).catch(() => false)
    if (!row || !ok) {
      if (fails.size > 10_000) fails.clear()
      fails.set(key, [...recentFails(key), Date.now()])
      throw new HttpError(401, BAD_LOGIN)
    }
    fails.delete(key)
    const token = randomBytes(32).toString('base64url')
    const now = Date.now()
    db.prepare('insert into sessions(token_hash, user_id, created_at, expires_at) values (?,?,?,?)').run(hashToken(token), row.id, now, now + SESSION_MS)
    db.prepare('update users set last_seen_at = ? where id = ?').run(now, row.id)
    db.prepare('delete from sessions where expires_at < ?').run(now)
    return { token, user: { id: row.id, username: row.username, role: row.role } }
  }

  async function requireUser(request: FastifyRequest, _reply: FastifyReply) {
    const header = request.headers.authorization ?? ''
    const token = header.startsWith('Bearer ') ? header.slice(7) : ''
    if (!token) throw new HttpError(401, 'Sesión no válida')
    const tokenHash = hashToken(token)
    const now = Date.now()
    const row = db.prepare(`select u.id, u.username, u.role, u.last_seen_at, s.expires_at
      from sessions s join users u on u.id = s.user_id
      where s.token_hash = ? and s.expires_at > ? and u.active = 1`).get(tokenHash, now) as any
    if (!row) throw new HttpError(401, 'Sesión no válida')
    // Sliding expiry, written at most once a day.
    if (row.expires_at < now + SESSION_MS - DAY) db.prepare('update sessions set expires_at = ? where token_hash = ?').run(now + SESSION_MS, tokenHash)
    if (!row.last_seen_at || row.last_seen_at < now - DAY) db.prepare('update users set last_seen_at = ? where id = ?').run(now, row.id)
    request.user = { id: row.id, username: row.username, role: row.role }
    request.tokenHash = tokenHash
  }

  async function requireAdmin(request: FastifyRequest, reply: FastifyReply) {
    await requireUser(request, reply)
    if (request.user.role !== 'admin') throw new HttpError(403, 'Solo para administradores')
  }

  return { login, requireUser, requireAdmin }
}
export type Auth = ReturnType<typeof makeAuth>
