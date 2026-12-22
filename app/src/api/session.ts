import type { User } from '../../../shared/api'
import { apiBase, checkServer, isNative, normalizeServer, setServer } from './server'

export { apiBase, isNative }

export type AuthCode = 'bad-credentials' | 'too-many' | 'expired'
export class AuthError extends Error {
  constructor(public code: AuthCode) { super(code) }
}

const KEY = 'leer.session'
interface Stored { token: string; user: User }
type Listener = (user: User | null) => void
const listeners = new Set<Listener>()

function read(): Stored | null {
  try {
    const s = JSON.parse(localStorage.getItem(KEY) ?? 'null')
    return s && typeof s.token === 'string' && s.user ? s : null
  } catch {
    return null
  }
}
function write(s: Stored | null) {
  if (s) localStorage.setItem(KEY, JSON.stringify(s)); else localStorage.removeItem(KEY)
  for (const l of listeners) l(s?.user ?? null)
}

/** For the few requests the browser makes on its own (reading a PDF in pieces). */
export const authHeader = (): Record<string, string> => { const s = read(); return s ? { authorization: `Bearer ${s.token}` } : {} }
export const currentUser = (): User | null => read()?.user ?? null
export function onSessionChange(l: Listener) {
  listeners.add(l)
  return () => { listeners.delete(l) }
}

/** `server` is what the person typed; only the installed apps ask for it. It is kept once the sign-in works. */
export async function login(username: string, password: string, server?: string): Promise<User> {
  const url = server === undefined ? null : normalizeServer(server)
  if (url !== null) await checkServer(url)
  const base = url === null ? apiBase() : `${url}/leer/api`
  const res = await fetch(`${base}/auth/login`, {
    method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ username, password }),
  })
  if (res.status === 429) throw new AuthError('too-many')
  if (!res.ok) throw new AuthError('bad-credentials')
  const s = (await res.json()) as Stored
  if (url !== null) setServer(url)
  write({ token: s.token, user: s.user })
  return s.user
}

/** Ends the session on this device. Saved positions and downloads are kept. */
export async function logout(): Promise<void> {
  const s = read()
  write(null)
  if (!s) return
  try {
    await fetch(`${apiBase()}/auth/logout`, { method: 'POST', headers: { authorization: `Bearer ${s.token}` } })
  } catch { /* offline: the local session is gone anyway */ }
}

export async function apiFetch(path: string, init: RequestInit = {}): Promise<Response> {
  const s = read()
  if (!s) throw new AuthError('expired')
  const headers = new Headers(init.headers)
  headers.set('authorization', `Bearer ${s.token}`)
  const res = await fetch(apiBase() + path, { ...init, headers })
  if (res.status === 401) {
    // Only forget the session if it is still the one that was refused.
    if (read()?.token === s.token) write(null)
    throw new AuthError('expired')
  }
  return res
}
