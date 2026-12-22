import { describe, expect, test } from 'vitest'
import { bookmarkOn, fromLocation, renderScale, toLocation, toProgress } from './pdfPosition'

test('a page becomes its number as text and back', () => {
  expect(toLocation(37)).toBe('37')
  expect(fromLocation('37', 200)).toBe(37)
})
test('anything unusable opens on page 1', () => {
  expect(fromLocation('999', 200)).toBe(1)
  expect(fromLocation('0', 200)).toBe(1)
  expect(fromLocation('-4', 200)).toBe(1)
  expect(fromLocation(undefined, 200)).toBe(1)
  expect(fromLocation('abc', 200)).toBe(1)
  expect(fromLocation('epubcfi(/6/4)', 200)).toBe(1)
  expect(fromLocation('3.7', 200)).toBe(1)
})
test('a highlight made in the iPhone app knows its page', () => {
  expect(fromLocation('{"page":3,"start":120,"length":45,"estilo":"ondas"}', 200)).toBe(3)
  expect(fromLocation('{"page":999,"start":1,"length":4}', 200)).toBe(1)
  expect(fromLocation('{"page":"3"}', 200)).toBe(1)
  expect(fromLocation('{rota', 200)).toBe(1)
})
test('the bookmark button never takes a highlight for the bookmark of its page', () => {
  const highlight = { id: 'h', location: '{"page":3,"start":120,"length":45}', color: 'yellow' as const }
  const bookmark = { id: 'b', location: '3' }
  expect(bookmarkOn([highlight], 3, 200)).toBeUndefined()
  expect(bookmarkOn([highlight], 1, 200)).toBeUndefined()
  expect(bookmarkOn([highlight, bookmark], 3, 200)?.id).toBe('b')
})
test('progress is the page over the total', () => {
  expect(toProgress(200, 200)).toBe(1)
  expect(toProgress(1, 200)).toBe(0.005)
  expect(toProgress(1, 0)).toBe(0)
})

describe('renderScale', () => {
  test('draws at the screen density', () => {
    expect(renderScale(600, 800, 300, 2)).toBe(1)
    expect(renderScale(600, 800, 390, 3)).toBeCloseTo(1.95)
  })
  test('never asks for a canvas over 12 megapixels, which phones refuse to draw', () => {
    const s = renderScale(595, 842, 1925, 2) // tablet, zoomed in
    expect(595 * s * 842 * s).toBeLessThanOrEqual(12_000_000)
    expect(595 * s * 842 * s).toBeGreaterThan(11_000_000)
  })
})
