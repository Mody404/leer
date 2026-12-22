import 'fake-indexeddb/auto'
import '@testing-library/jest-dom/vitest'
import { cleanup } from '@testing-library/react'
import { afterEach } from 'vitest'

afterEach(() => {
  cleanup()
  localStorage.clear()
})

// jsdom lacks these; components only need them to exist.
class IO { observe() {} unobserve() {} disconnect() {} takeRecords() { return [] } }
;(globalThis as any).IntersectionObserver ??= IO
;(globalThis as any).ResizeObserver ??= IO
if (!URL.createObjectURL) {
  URL.createObjectURL = () => 'blob:test'
  URL.revokeObjectURL = () => {}
}
