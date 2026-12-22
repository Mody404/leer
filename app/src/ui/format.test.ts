import { expect, test } from 'vitest'
import { formatDuration, formatSize, percent, shiftPeriod, periodLabel, todayLocal } from './format'

test('sizes read the Spanish way', () => {
  expect(formatSize(1_468_006)).toBe('1,4 MB')
  expect(formatSize(5_000)).toBe('5 KB')
  expect(formatSize(300)).toBe('1 KB')
  expect(formatSize(52_428_800)).toBe('50 MB')
})
test('durations', () => {
  expect(formatDuration(12_000)).toBe('3 h 20 min')
  expect(formatDuration(3_600)).toBe('1 h')
  expect(formatDuration(2_700)).toBe('45 min')
  expect(formatDuration(40)).toBe('menos de 1 min')
})
test('percent rounds and never shows 100 before the end', () => {
  expect(percent(0.424)).toBe('42 %')
  expect(percent(0.999)).toBe('99 %')
  expect(percent(1)).toBe('100 %')
  expect(percent(0.001)).toBe('1 %')
  expect(percent(0)).toBe('0 %')
})
test('moving between periods', () => {
  expect(shiftPeriod('week', '2026-12-15', -1)).toBe('2026-12-08')
  expect(shiftPeriod('month', '2026-03-31', -1)).toBe('2026-02-01')
  expect(shiftPeriod('month', '2026-12-15', 1)).toBe('2027-01-01')
  expect(shiftPeriod('year', '2026-12-15', -1)).toBe('2025-01-01')
})
test('period labels', () => {
  expect(periodLabel('week', '2026-12-14', '2026-12-20')).toBe('14–20 dic 2026')
  expect(periodLabel('week', '2026-12-28', '2027-01-03')).toBe('28 dic – 3 ene 2027')
  expect(periodLabel('month', '2026-12-01', '2026-12-31')).toBe('diciembre 2026')
  expect(periodLabel('year', '2026-01-01', '2026-12-31')).toBe('2026')
})
test('today is a local date', () => {
  expect(todayLocal(new Date(2026, 11, 5, 23, 59))).toBe('2026-12-05')
})
