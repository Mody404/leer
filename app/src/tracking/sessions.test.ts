import { beforeEach, expect, test, vi } from 'vitest'
import { db } from '../db/db'
import { createTracker, localDay } from './sessions'

vi.mock('../progress/sync', () => ({ scheduleFlush: vi.fn() }))

let t: number
const now = () => t
const sessions = async () => (await db.outbox.toArray()).filter(o => o.kind === 'session').map(o => o.payload as any)
beforeEach(async () => {
  await db.outbox.clear()
  t = new Date(2026, 11, 15, 22, 0, 0).getTime()
})

test('steady reading for five minutes is a 300-second session', async () => {
  const tr = createTracker('b', now)
  const start = t
  for (let i = 0; i <= 10; i++) { tr.activity(0.1 + i * 0.01); if (i < 10) t += 30_000 }
  await tr.stop()
  const [s] = await sessions()
  expect(s).toMatchObject({ bookId: 'b', seconds: 300, startedAt: start, endedAt: t, day: '2026-12-15', progressFrom: 0.1 })
  expect(s.progressTo).toBeCloseTo(0.2)
  expect(s.id).toMatch(/.{8,}/)
})

test('a ten-minute gap without turning a page adds at most 120 seconds', async () => {
  const tr = createTracker('b', now)
  tr.activity(0.1); t += 60_000
  tr.activity(0.2); t += 600_000
  tr.activity(0.3); t += 60_000
  tr.activity(0.4)
  await tr.stop()
  expect((await sessions())[0].seconds).toBe(60 + 120 + 60)
})

test('time while the app is hidden is not counted', async () => {
  const tr = createTracker('b', now)
  tr.activity(0.1); t += 30_000
  tr.pause(); t += 90_000
  tr.activity(0.2); t += 30_000
  tr.activity(0.3)
  await tr.stop()
  expect((await sessions())[0].seconds).toBe(60)
})

test('under ten seconds nothing is recorded', async () => {
  const tr = createTracker('b', now)
  tr.activity(0.1); t += 8000
  tr.activity(0.2)
  await tr.stop()
  expect(await sessions()).toEqual([])
})

test('stopping twice records once, and a tracker that never saw activity records nothing', async () => {
  const tr = createTracker('b', now)
  tr.activity(0.1); t += 60_000
  tr.activity(0.2)
  await tr.stop()
  await tr.stop()
  expect(await sessions()).toHaveLength(1)
  await createTracker('c', now).stop()
  expect(await sessions()).toHaveLength(1)
})

test('the day is the local date when the session started, even past midnight', async () => {
  t = new Date(2026, 11, 15, 23, 58, 0).getTime()
  const tr = createTracker('b', now)
  tr.activity(0.1); t += 100_000
  tr.activity(0.2); t += 100_000
  tr.activity(0.3)
  await tr.stop()
  expect((await sessions())[0].day).toBe('2026-12-15')
})

test('a long sitting is cut into pieces of at most 30 minutes that add up', async () => {
  const tr = createTracker('b', now)
  for (let i = 0; i <= 80; i++) { tr.activity(i / 100); if (i < 80) t += 60_000 }
  await tr.stop()
  const all = await sessions()
  expect(all.length).toBeGreaterThanOrEqual(2)
  expect(Math.max(...all.map(s => s.seconds))).toBeLessThanOrEqual(1800)
  expect(all.reduce((n, s) => n + s.seconds, 0)).toBe(80 * 60)
  for (const s of all) expect(s.seconds).toBeLessThanOrEqual((s.endedAt - s.startedAt) / 1000 + 5)
})

test('localDay formats a local date', () => {
  expect(localDay(new Date(2026, 0, 5, 12).getTime())).toBe('2026-01-05')
})

test('a checkpoint saves the time so far, and reading on starts a new piece', async () => {
  const tr = createTracker('b', now)
  tr.activity(0.1); t += 30_000
  tr.activity(0.2)
  await tr.checkpoint()
  expect((await sessions()).map(s => s.seconds)).toEqual([30])
  t += 600_000 // away
  tr.activity(0.2); t += 20_000
  tr.activity(0.3)
  await tr.stop()
  const all = (await sessions()).sort((a, b) => a.startedAt - b.startedAt)
  expect(all.map(s => s.seconds)).toEqual([30, 20])
  expect(all[1].progressFrom).toBe(0.2)
})

test('a checkpoint with nothing read records nothing', async () => {
  const tr = createTracker('b', now)
  await tr.checkpoint()
  await tr.checkpoint()
  expect(await sessions()).toEqual([])
})
