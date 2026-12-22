import { act, render, renderHook, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { beforeEach, expect, test, vi } from 'vitest'
import { db } from '../db/db'
import { getPosition } from '../progress/store'
import * as sync from '../progress/sync'
import { Toaster } from '../ui/Toast'
import { useReadingPosition } from './useReadingPosition'

vi.mock('../progress/sync')
const s = vi.mocked(sync)
const pos = (location: string, progress = 0.5) => ({ location, progress, updatedAt: 1000, finished: false })

beforeEach(async () => {
  await Promise.all([db.positions.clear(), db.outbox.clear()])
  s.openBook.mockResolvedValue({ position: null, jumped: false, previous: null })
  s.flushNow.mockResolvedValue()
})

test('gives the starting position once known', async () => {
  s.openBook.mockResolvedValue({ position: pos('A'), jumped: false, previous: null })
  const { result } = renderHook(() => useReadingPosition('b'))
  expect(result.current.ready).toBe(false)
  await waitFor(() => expect(result.current.ready).toBe(true))
  expect(result.current.initial).toEqual(pos('A'))
})

test('reporting saves on the device first and then schedules the upload', async () => {
  const { result } = renderHook(() => useReadingPosition('b'))
  await waitFor(() => expect(result.current.ready).toBe(true))
  let savedWhenScheduled: unknown
  s.scheduleFlush.mockImplementation(() => { savedWhenScheduled = 'pending'; void getPosition('b').then(p => { savedWhenScheduled = p }) })
  await act(async () => { await result.current.report('L2', 0.3) })
  await waitFor(() => expect(savedWhenScheduled).toMatchObject({ location: 'L2', progress: 0.3, finished: false }))
  expect(s.scheduleFlush).toHaveBeenCalledTimes(1)
})

test('reaching the end marks the book finished', async () => {
  const { result } = renderHook(() => useReadingPosition('b'))
  await waitFor(() => expect(result.current.ready).toBe(true))
  await act(async () => { await result.current.report('END', 0.995) })
  expect(await getPosition('b')).toMatchObject({ finished: true })
})

test('a jump from another device is announced and can be undone', async () => {
  s.openBook.mockResolvedValue({ position: pos('REMOTE', 0.8), jumped: true, previous: pos('MINE', 0.2) })
  const onUndo = vi.fn()
  function Probe() {
    useReadingPosition('b', { onUndo })
    return <Toaster />
  }
  render(<Probe />)
  expect(await screen.findByText('Vuelto a la posición de tu otro dispositivo')).toBeInTheDocument()
  await userEvent.click(screen.getByRole('button', { name: 'Deshacer' }))
  await waitFor(() => expect(onUndo).toHaveBeenCalledWith(pos('MINE', 0.2)))
  expect(await getPosition('b')).toMatchObject({ location: 'MINE', progress: 0.2 })
})

test('closing the book records the reading time and sends what is pending', async () => {
  const { result, unmount } = renderHook(() => useReadingPosition('b'))
  await waitFor(() => expect(result.current.ready).toBe(true))
  const t0 = Date.now()
  const spy = vi.spyOn(Date, 'now')
  spy.mockReturnValue(t0)
  await act(async () => { await result.current.report('L1', 0.1) })
  spy.mockReturnValue(t0 + 60_000)
  await act(async () => { await result.current.report('L2', 0.2) })
  unmount()
  await waitFor(async () => expect(await db.outbox.count()).toBe(1))
  expect(((await db.outbox.toArray())[0].payload as any).seconds).toBe(60)
  await waitFor(() => expect(s.flushNow).toHaveBeenCalled())
})

test('sending the app to the background records the time read so far, without closing the book', async () => {
  const { result } = renderHook(() => useReadingPosition('b'))
  await waitFor(() => expect(result.current.ready).toBe(true))
  const t0 = Date.now()
  const spy = vi.spyOn(Date, 'now')
  spy.mockReturnValue(t0)
  await act(async () => { await result.current.report('L1', 0.1) })
  spy.mockReturnValue(t0 + 60_000)
  await act(async () => { await result.current.report('L2', 0.2) })
  vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('hidden')
  document.dispatchEvent(new Event('visibilitychange'))
  await waitFor(async () => expect(await db.outbox.count()).toBe(1))
  expect(((await db.outbox.toArray())[0].payload as any).seconds).toBe(60)
})
