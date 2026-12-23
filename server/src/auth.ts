import { createHash, randomBytes, randomInt } from 'node:crypto'
import argon2 from 'argon2'
import type Database from 'better-sqlite3'
import type { FastifyReply, FastifyRequest } from 'fastify'
import type { Role, User } from '../../shared/api'
import { HttpError, ValidationError } from './errors'

export { ValidationError }

const HOUR = 3_600_000, DAY = 24 * HOUR
export const SESSION_MS = 90 * DAY
const WINDOW_MS = 15 * 60_000
const MAX_FAILS = 5, MAX_FAILS_ADDRESS = 40
const MAX_CODE_FAILS = 8, MAX_CODE_FAILS_ALL = 200
const LINK_MS = 10 * 60_000, INVITE_MS = 7 * DAY, MOST_INVITES = 40
/** Without I, L, O nor U. */
const LETTERS = '0123456789ABCDEFGHJKMNPQRSTVWXYZ', CODE_LENGTH = 8
export const BAD_CODE = 'Ese código no vale o ha caducado'
const tooMany = () => new HttpError(429, 'Demasiados intentos. Prueba dentro de 15 minutos')
export const BAD_LOGIN = 'Usuario o contraseña incorrectos'

declare module 'fastify' {
  interface FastifyRequest { user: User; tokenHash: string }
}

/** What the app says it runs on, to tell one session from another. */
function deviceOf(req: FastifyRequest): string | null {
  const said = req.headers['x-leer-device']
  if (typeof said === 'string') { try { return decodeURIComponent(said).replace(/[\p{C}<>]/gu, '').trim().slice(0, 60) || null } catch { return null } }
  return /Android/.test(req.headers['user-agent'] ?? '') ? 'Android' : null
}
/** Names a session to its owner without saying anything of its token. */
export const sessionId = (tokenHash: string) => hashToken(`sesión|${tokenHash}`).slice(0, 16)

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
  // Someone may have taken the name while the password was being worked on.
  const { lastInsertRowid, changes } = db.prepare('insert or ignore into users(username, pass_hash, role, active, created_at) values (?,?,?,1,?)')
    .run(o.username, hash, o.role, Date.now())
  if (!changes) throw new HttpError(409, 'Ese nombre ya existe')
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

  /** Counts a try before it is known how it ends: many at the same time would otherwise all get through. */
  function tryOnce(...limits: [key: string, most: number][]) {
    if (limits.some(([k, most]) => recentFails(k).length >= most)) throw tooMany()
    tidy()
    const now = Date.now()
    for (const [k] of limits) fails.set(k, [...recentFails(k), now])
    return { good() {
      fails.delete(limits[0][0])
      for (const [k] of limits.slice(1)) { const l = recentFails(k), i = l.indexOf(now); if (i >= 0) l.splice(i, 1); if (l.length) fails.set(k, l); else fails.delete(k) }
    } }
  }
  /** The oldest go first: emptying it would let someone wipe out their own count. */
  const tidy = () => {
    if (fails.size <= 10_000) return
    for (const k of [...fails.keys()]) recentFails(k)
    for (const k of fails.keys()) { if (fails.size <= 9_000) break; if (!k.startsWith('dirección|')) fails.delete(k) }
  }

  async function login(username: string, password: string, ip: string): Promise<{ token: string; user: User }> {
    const took = tryOnce([`${username.toLowerCase()}|${ip}`, MAX_FAILS], [`dirección|${ip}`, MAX_FAILS_ADDRESS])
    const row = db.prepare('select * from users where username = ? and active = 1').get(username) as any
    // Verify against a throwaway hash when the user does not exist, so both cases take as long.
    dummyHash ??= argon2.hash('no-user-has-this-password', { type: argon2.argon2id })
    const ok = await argon2.verify(row ? row.pass_hash : await dummyHash, password).catch(() => false)
    if (!row || !ok) throw new HttpError(401, BAD_LOGIN)
    // While it was being worked out the password may have been changed, or the account closed.
    if (!db.prepare('select 1 from users where id = ? and pass_hash = ? and active = 1').get(row.id, row.pass_hash)) throw new HttpError(401, BAD_LOGIN)
    took.good()
    return open(row)
  }

  function open(row: { id: number; username: string; role: Role }): { token: string; user: User } {
    const token = randomBytes(32).toString('base64url')
    const now = Date.now()
    db.prepare('insert into sessions(token_hash, user_id, created_at, expires_at) values (?,?,?,?)').run(hashToken(token), row.id, now, now + SESSION_MS)
    db.prepare('update users set last_seen_at = ? where id = ?').run(now, row.id)
    db.prepare('delete from sessions where expires_at < ?').run(now)
    return { token, user: { id: row.id, username: row.username, role: row.role } }
  }

  // ---- Coming in with a code instead of a password.

  /** One use only, and told once: here only its mark is kept. */
  function makeCode(userId: number, invite: boolean): { code: string; expiresAt: number } {
    const now = Date.now(), expiresAt = now + (invite ? INVITE_MS : LINK_MS)
    db.prepare('delete from codes where expires_at < ?').run(now)
    // Showing a new one puts the one before out of use.
    if (!invite) db.prepare('delete from codes where user_id = ? and invite = 0').run(userId)
    // Each look at the screen makes one: the oldest go, or after a few there would be no inviting anyone for a week.
    else db.prepare('delete from codes where user_id = ? and invite = 1 and code_hash not in (select code_hash from codes where user_id = ? and invite = 1 order by created_at desc, rowid desc limit ?)').run(userId, userId, MOST_INVITES - 1)
    const code = Array.from({ length: CODE_LENGTH }, () => LETTERS[randomInt(LETTERS.length)]).join('')
    db.prepare('insert into codes(code_hash, user_id, invite, created_at, expires_at) values (?,?,?,?,?)').run(hashToken(code), userId, invite ? 1 : 0, now, expiresAt)
    return { code: `${code.slice(0, 4)}-${code.slice(4)}`, expiresAt }
  }

  /** nil without a name when it is an invitation: whoever comes has to choose one first. */
  async function useCode(typed: string, ip: string, who?: { username: string; password: string }): Promise<{ token: string; user: User } | null> {
    const key = `código|${ip}`
    if (recentFails(key).length >= MAX_CODE_FAILS || recentFails('código').length >= MAX_CODE_FAILS_ALL) throw tooMany()
    // Easily mistaken ones are not used, so there is no doubt about what was meant.
    const hash = hashToken(typed.toUpperCase().replace(/[^A-Z0-9]/g, '').replace(/O/g, '0').replace(/[IL]/g, '1'))
    const find = () => db.prepare(`select c.invite, u.id, u.username, u.role from codes c join users u on u.id = c.user_id and u.active = 1
      where c.code_hash = ? and c.expires_at > ? and (c.invite = 0 or u.role = 'admin')`).get(hash, Date.now()) as any
    const row = find()
    if (!row) {
      tidy()
      for (const k of [key, 'código']) fails.set(k, [...recentFails(k), Date.now()])
      throw new HttpError(401, BAD_CODE)
    }
    const spend = () => db.prepare('delete from codes where code_hash = ?').run(hash).changes === 1
    if (!row.invite) {
      if (!spend()) throw new HttpError(401, BAD_CODE)
      return open(row)
    }
    if (!who) return null
    const user = await createUser(db, { ...who, role: 'user' })
    // Two at once with the same invitation: only one comes in.
    if (!spend()) { db.prepare('delete from users where id = ?').run(user.id); throw new HttpError(401, BAD_CODE) }
    return open(user)
  }

  async function requireUser(request: FastifyRequest, _reply: FastifyReply) {
    const header = request.headers.authorization ?? ''
    const token = header.startsWith('Bearer ') ? header.slice(7) : ''
    if (!token) throw new HttpError(401, 'Sesión no válida')
    const tokenHash = hashToken(token)
    const now = Date.now()
    const row = db.prepare(`select u.id, u.username, u.role, u.last_seen_at, s.expires_at, s.device, s.used_at
      from sessions s join users u on u.id = s.user_id
      where s.token_hash = ? and s.expires_at > ? and u.active = 1`).get(tokenHash, now) as any
    if (!row) throw new HttpError(401, 'Sesión no válida')
    // Sliding expiry, written at most once a day.
    if (row.expires_at < now + SESSION_MS - DAY) db.prepare('update sessions set expires_at = ? where token_hash = ?').run(now + SESSION_MS, tokenHash)
    if (!row.last_seen_at || row.last_seen_at < now - DAY) db.prepare('update users set last_seen_at = ? where id = ?').run(now, row.id)
    const device = deviceOf(request) ?? row.device
    if (device !== row.device || !row.used_at || row.used_at < now - HOUR) db.prepare('update sessions set device = ?, used_at = ? where token_hash = ?').run(device, now, tokenHash)
    request.user = { id: row.id, username: row.username, role: row.role }
    request.tokenHash = tokenHash
  }

  async function requireAdmin(request: FastifyRequest, reply: FastifyReply) {
    await requireUser(request, reply)
    if (request.user.role !== 'admin') throw new HttpError(403, 'Solo para administradores')
  }

  return { login, tryOnce, makeCode, useCode, requireUser, requireAdmin }
}
export type Auth = ReturnType<typeof makeAuth>
