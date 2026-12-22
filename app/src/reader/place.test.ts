import { describe, expect, it } from 'vitest'
import { place } from './place'

describe('place', () => {
  it('goes to the exact spot when this app wrote it down', () => {
    expect(place('epubcfi(/6/4!/4/2)', 0.3)).toEqual({ cfi: 'epubcfi(/6/4!/4/2)' })
  })
  it('goes by progress when the iPhone app wrote it down', () => {
    const json = JSON.stringify({ href: 'c1.xhtml', type: 'application/xhtml+xml', locations: { progression: 0.5, totalProgression: 0.42 } })
    expect(place(json, 0.3)).toEqual({ fraction: 0.42 })
    expect(place(json)).toEqual({ fraction: 0.42 })
  })
  it('falls back to the saved progress', () => {
    expect(place('{broken', 0.3)).toEqual({ fraction: 0.3 })
    expect(place('', 0.3)).toEqual({ fraction: 0.3 })
    expect(place('12')).toBeNull()
  })
})
