import { afterEach, expect, test, vi } from 'vitest'
import { renderHook } from '@testing-library/react'

const setStyle = vi.hoisted(() => vi.fn(async () => {}))
vi.mock('@capacitor/status-bar', () => ({ StatusBar: { setStyle }, Style: { Dark: 'DARK', Light: 'LIGHT', Default: 'DEFAULT' } }))
import { useStatusBar } from './statusBar'

const on = (platform: string) => { (globalThis as any).Capacitor = { getPlatform: () => platform } }
afterEach(() => { delete (globalThis as any).Capacitor })

test('on iOS the clock and battery stay readable over the page colour, and go back to normal on leaving', async () => {
  on('ios')
  const h = renderHook(({ bg }) => useStatusBar(bg), { initialProps: { bg: '#000000' } })
  await vi.waitFor(() => expect(setStyle).toHaveBeenLastCalledWith({ style: 'DARK' }))
  h.rerender({ bg: '#EFE6D5' })
  await vi.waitFor(() => expect(setStyle).toHaveBeenLastCalledWith({ style: 'LIGHT' }))
  h.unmount()
  await vi.waitFor(() => expect(setStyle).toHaveBeenLastCalledWith({ style: 'DEFAULT' }))
})

test('nothing is touched in a browser or on Android', async () => {
  renderHook(() => useStatusBar('#000000'))
  on('android')
  renderHook(() => useStatusBar('#000000'))
  await new Promise(r => setTimeout(r, 30))
  expect(setStyle).not.toHaveBeenCalled()
})
