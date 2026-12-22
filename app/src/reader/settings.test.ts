import { beforeEach, expect, test, vi } from 'vitest'
import { db } from '../db/db'
import { clean, DEFAULTS, loadSettings, resolveTheme, saveSettings } from './settings'

vi.mock('../api/client', () => ({ putSettings: vi.fn().mockResolvedValue(undefined), getSettings: vi.fn().mockResolvedValue({}) }))
beforeEach(async () => { await db.kv.clear() })

test('defaults before anything is saved', async () => {
  expect(DEFAULTS).toEqual({
    fontSize: 17, theme: 'claro', flow: 'paginas', font: 'literata', lineHeight: 1.6, margin: 32,
    weight: 'normal', justify: false, animated: true, awake: true, brightness: 1, voiceRate: 1, pdfTint: true,
  })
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

test('settings saved by an earlier version keep working, and gain the new ones', () => {
  expect(clean({ fontSize: 20, theme: 'sepia', font: 'sistema' })).toEqual({ ...DEFAULTS, fontSize: 20, theme: 'sepia', font: 'sistema' })
  expect(clean({ brightness: 0, voiceRate: 9, weight: 'x' })).toMatchObject({ brightness: 0.3, voiceRate: 2, weight: 'normal' })
})
test('the automatic theme follows the device', () => {
  expect(resolveTheme('auto', true)).toBe('oscuro')
  expect(resolveTheme('auto', false)).toBe('claro')
  expect(resolveTheme('sepia', true)).toBe('sepia')
})
