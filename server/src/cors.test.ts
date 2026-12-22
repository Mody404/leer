import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { beforeEach, expect, test } from 'vitest'
import { API, makeKit, type Kit } from './testkit'

let k: Kit
beforeEach(async () => { k = await makeKit() })

const preflight = (origin: string) => k.app.inject({
  method: 'OPTIONS', url: `${API}/books`,
  headers: { origin, 'access-control-request-method': 'GET', 'access-control-request-headers': 'authorization' },
})

test.each(['https://localhost', 'capacitor://localhost'])('the Android app (%s) may call the API with its token', async origin => {
  const res = await preflight(origin)
  expect(res.statusCode).toBeLessThan(300)
  expect(res.headers['access-control-allow-origin']).toBe(origin)
  expect(String(res.headers['access-control-allow-headers']).toLowerCase()).toContain('authorization')
  expect(String(res.headers['access-control-allow-methods'])).toMatch(/PUT/)
  expect(String(res.headers['access-control-allow-methods'])).toMatch(/DELETE/)
  expect(String(res.headers['access-control-allow-methods'])).toMatch(/PATCH/)
})

test('other sites get no permission', async () => {
  const res = await preflight('https://otro.example')
  expect(res.headers['access-control-allow-origin']).toBeUndefined()
  const get = await k.req('GET', '/books', k.tokens.ana, undefined, { origin: 'https://otro.example' })
  expect(get.headers['access-control-allow-origin']).toBeUndefined()
})

test('a real request from the app carries the permission and lets it read download size and ranges', async () => {
  const res = await k.req('GET', '/books', k.tokens.ana, undefined, { origin: 'https://localhost' })
  expect(res.statusCode).toBe(200)
  expect(res.headers['access-control-allow-origin']).toBe('https://localhost')
  expect(String(res.headers['access-control-expose-headers']).toLowerCase()).toContain('content-length')
})

test('the Android installer is served once it has been uploaded', async () => {
  expect((await k.app.inject({ method: 'GET', url: '/leer/leer.apk' })).statusCode).toBe(404)
  mkdirSync(join(k.dataDir, 'public'), { recursive: true })
  writeFileSync(join(k.dataDir, 'public', 'leer.apk'), 'PK-fake')
  const res = await k.app.inject({ method: 'GET', url: '/leer/leer.apk' })
  expect(res.statusCode).toBe(200)
  expect(res.headers['content-type']).toBe('application/vnd.android.package-archive')
  expect(res.headers['cache-control']).toBe('no-cache')
  expect(res.body).toBe('PK-fake')
  const head = await k.app.inject({ method: 'HEAD', url: '/leer/leer.apk' })
  expect(head.statusCode).toBe(200)
})
