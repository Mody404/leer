import type {
  AdminUser, BookDetail, BookSummary, Bookmark, Category, Home, Page, Period, Position, ReadingSession, Recap, Role, ScanResult, Sort, Status,
} from '../../../shared/api'
import { apiFetch } from './session'

export class ApiError extends Error {
  constructor(public status: number, message: string) { super(message) }
}

async function fail(res: Response): Promise<never> {
  let message = 'No se ha podido completar'
  try { message = (await res.json()).message ?? message } catch { /* not JSON */ }
  throw new ApiError(res.status, message)
}
async function get<T>(path: string): Promise<T> {
  const res = await apiFetch(path)
  if (!res.ok) await fail(res)
  return res.json()
}
async function send<T = unknown>(method: string, path: string, body?: unknown, extra: RequestInit = {}): Promise<T> {
  const res = await apiFetch(path, {
    method, ...extra,
    ...(body === undefined ? {} : { headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) }),
  })
  if (!res.ok) await fail(res)
  return res.json()
}
const enc = encodeURIComponent

export interface ListOptions { page: number; sort: Sort; status: Status; category?: string; author?: string; series?: string; q?: string }

export const getCategories = () => get<Category[]>('/categories')
export function listBooks(o: ListOptions): Promise<Page<BookSummary>> {
  const qs = new URLSearchParams()
  for (const [k, v] of Object.entries(o)) if (v !== undefined && v !== '') qs.set(k, String(v))
  return get(`/books?${qs}`)
}
export const getHome = () => get<Home>('/home')
export const getBook = (id: string) => get<BookDetail>(`/books/${enc(id)}`)

async function data(path: string, onProgress?: (received: number, total: number) => void): Promise<ArrayBuffer> {
  const res = await apiFetch(path)
  if (!res.ok) await fail(res)
  const total = Number(res.headers.get('content-length')) || 0
  if (!onProgress || !res.body || !total) return res.arrayBuffer()
  const reader = res.body.getReader()
  const out = new Uint8Array(total)
  let received = 0
  for (;;) {
    const { done, value } = await reader.read()
    if (done) break
    if (received + value.length > out.length) throw new TypeError('La descarga no coincide con el tamaño anunciado')
    out.set(value, received)
    received += value.length
    onProgress(received, total)
  }
  if (received !== total) throw new TypeError('Descarga incompleta')
  return out.buffer
}
export const fetchBookData = (id: string, onProgress?: (received: number, total: number) => void) => data(`/books/${enc(id)}/file`, onProgress)
export const fetchCoverData = (id: string, w: 240 | 480) => data(`/books/${enc(id)}/cover?w=${w}`)

export async function getProgress(id: string): Promise<Position | null> {
  const res = await apiFetch(`/progress/${enc(id)}`)
  if (res.status === 404) return null
  if (!res.ok) await fail(res)
  return res.json()
}
export async function putProgress(id: string, p: Position, o: { keepalive?: boolean } = {}): Promise<{ ok: true } | { ok: false; server: Position }> {
  const res = await apiFetch(`/progress/${enc(id)}`, {
    method: 'PUT', headers: { 'content-type': 'application/json' }, body: JSON.stringify(p), ...(o.keepalive ? { keepalive: true } : {}),
  })
  if (res.status === 409) return { ok: false, server: await res.json() }
  if (!res.ok) await fail(res)
  return { ok: true }
}

export const listBookmarks = (bookId: string) => get<Bookmark[]>(`/books/${enc(bookId)}/bookmarks`)
export const putBookmark = async (b: Bookmark) => { await send('PUT', `/bookmarks/${enc(b.id)}`, b) }
export const deleteBookmark = async (id: string) => { await send('DELETE', `/bookmarks/${enc(id)}`) }
export const postSessions = async (s: ReadingSession[]) => { await send('POST', '/sessions', s) }
export const getRecap = (period: Period, date: string) => get<Recap>(`/recap?period=${period}&date=${date}&tz=${-new Date().getTimezoneOffset()}`)
export const getSettings = () => get<Record<string, unknown>>('/settings')
export const putSettings = async (v: Record<string, unknown>) => { await send('PUT', '/settings', v) }
export const changePassword = async (current: string, next: string) => { await send('POST', '/me/password', { current, next }) }

export const admin = {
  listUsers: () => get<AdminUser[]>('/admin/users'),
  createUser: (u: { username: string; password: string; role: Role }) => send<AdminUser>('POST', '/admin/users', u),
  updateUser: (id: number, patch: { active?: boolean; password?: string; role?: Role }) => send<AdminUser>('PATCH', `/admin/users/${id}`, patch),
  deleteUser: async (id: number) => { await send('DELETE', `/admin/users/${id}`) },
  rescan: () => send<ScanResult>('POST', '/admin/rescan'),
}
