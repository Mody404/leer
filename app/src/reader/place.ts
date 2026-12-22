/** Where a saved place is. The iPhone app writes its own kind (JSON), which here is found by how far into the book it is. */
export function place(location: string, progress?: number): { cfi: string } | { fraction: number } | null {
  if (location.startsWith('epubcfi(')) return { cfi: location }
  if (location.startsWith('{')) {
    try {
      const at = JSON.parse(location)?.locations?.totalProgression
      if (typeof at === 'number') return { fraction: at }
    } catch { /* go by the saved progress */ }
  }
  return progress === undefined ? null : { fraction: progress }
}
