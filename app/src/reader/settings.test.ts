import { beforeEach, expect, test, vi } from 'vitest'
import { db } from '../db/db'
import { DEFAULTS, loadSettings, saveSettings } from './settings'

vi.mock('../api/client', () => ({ putSettings: vi.fn().mockResolvedValue(undefined), getSettings: vi.fn().mockResolvedValue({}) }))
beforeEach(async () => { await db.kv.clear() })

test('defaults before anything is saved', async () => {
  expect(DEFAULTS).toEqual({ fontSize: 17, theme: 'claro', flow: 'paginas', font: 'literata', lineHeight: 1.6, margin: 32 })
  expect(await loadSettings()).toEqual(DEFAULTS)
})
test('what is saved comes back', async () => {
  await saveSettings({ ...DEFAULTS, theme: 'sepia', fontSize: 20 })
  expect(await loadSettings()).toEqual({ ...DEFAULTS, theme: 'sepia', fontSize: 20 })
})
test('font size is kept between 12 and 30', async () => {
  expect((await saveSettings({ ...DEFAULTS, fontSize: 5 })).fontSize).toBe(12)
  expect((await saveSettings({ ...DEFAULTS, fontSize: 99 })).fontSize).toBe(30)
})
test('junk stored values fall back to defaults field by field', async () => {
  await db.kv.put({ key: 'reader', value: { theme: 'fucsia', fontSize: 'big', flow: 'desplazar' } })
  expect(await loadSettings()).toEqual({ ...DEFAULTS, flow: 'desplazar' })
})
