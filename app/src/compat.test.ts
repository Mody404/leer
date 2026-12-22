import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest'

const saved = { o: (Object as any).groupBy, m: (Map as any).groupBy }

describe('older iPhones and iPads (iOS 16.4 onwards)', () => {
  beforeEach(() => { delete (Object as any).groupBy; delete (Map as any).groupBy; vi.resetModules() })
  afterEach(() => { (Object as any).groupBy = saved.o; (Map as any).groupBy = saved.m })

  test('the grouping functions the epub reader needs are supplied when the system lacks them', async () => {
    await import('./compat')
    const byParity = (Object as any).groupBy([1, 2, 3], (n: number) => (n % 2 ? 'odd' : 'even'))
    expect({ ...byParity }).toEqual({ odd: [1, 3], even: [2] })
    const byKey = (Map as any).groupBy(['a', 'bb', 'c'], (s: string, i: number) => (i === 2 ? null : s.length))
    expect([...byKey]).toEqual([[1, ['a']], [2, ['bb']], [null, ['c']]])
  })

  test('the PDF engine is always the build made for older systems', () => {
    const sources = Object.values((import.meta as any).glob('./reader/*.{ts,tsx}', { eager: true, query: '?raw', import: 'default' })) as string[]
    const imports = sources.flatMap(src => [...src.matchAll(/^import (?!type).*'(pdfjs-dist[^']*)'/gm)].map(m => m[1]))
    expect(imports.length).toBeGreaterThan(0)
    for (const i of imports) expect(i).toContain('pdfjs-dist/legacy/')
  })
})
