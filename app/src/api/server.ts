// Which Leer server this device talks to. In a browser it is always the one that served the page;
// the installed iOS and Android apps ask for its address when signing in.

export type ServerErrorCode = 'invalid' | 'needs-https' | 'no-server'
export class ServerError extends Error {
  constructor(public code: ServerErrorCode) { super(code) }
}

const KEY = 'leer.server'
/** Optional: someone building the app for their own people can fill the address in beforehand. */
const PRESET: string = (import.meta.env.VITE_LEER_SERVER || '').replace(/\/+$/, '')

const capacitor = () => (globalThis as any).Capacitor
export const isNative = () => !!capacitor()?.isNativePlatform?.()
export const getServer = (): string => (isNative() ? localStorage.getItem(KEY) || PRESET : '')
export const setServer = (url: string) => localStorage.setItem(KEY, url)
export const apiBase = () => `${getServer()}/leer/api`

/** "libros.example.org/leer/" → "https://libros.example.org" */
export function normalizeServer(typed: string): string {
  const text = typed.trim()
  let url: URL
  try {
    if (!text || /\s/.test(text)) throw 0
    url = new URL(/^[a-z][a-z0-9+.-]*:\/\//i.test(text) ? text : `https://${text}`)
  } catch {
    throw new ServerError('invalid')
  }
  if (!/^https?:$/.test(url.protocol) || !url.hostname || url.username) throw new ServerError('invalid')
  // Android's web view refuses plain http from inside the app.
  if (url.protocol === 'http:' && capacitor()?.getPlatform?.() === 'android') throw new ServerError('needs-https')
  return url.origin
}

/** Makes sure a Leer server answers there, before any password is sent to it. */
export async function checkServer(url: string): Promise<void> {
  try {
    const res = await fetch(`${url}/leer/api/health`, { cache: 'no-store' })
    if (res.ok && (await res.json())?.ok === true) return
  } catch { /* unreachable, or some other website */ }
  throw new ServerError('no-server')
}

/** Tells apart what is stored on this device for each server. Empty for a browser and for the preset server. */
export function serverTag(): string {
  const url = getServer()
  return !url || url === PRESET ? '' : `@${url.replace(/^https:\/\//, '')}`
}
