import { useCallback, useEffect, useRef, useState } from 'react'
import type { Position } from '../../../shared/api'
import { getPosition, savePosition } from '../progress/store'
import { flushNow, openBook, scheduleFlush } from '../progress/sync'
import { createTracker, type Tracker } from '../tracking/sessions'
import { toast } from '../ui/Toast'

const END = 0.99

/**
 * Where to open a book, and how to report where the reader is.
 * Every report is saved on the device first; uploads follow on their own.
 */
export function useReadingPosition(bookId: string, opts: { onUndo?: (previous: Position) => void } = {}) {
  const [state, setState] = useState<{ initial: Position | null; ready: boolean }>({ initial: null, ready: false })
  const tracker = useRef<Tracker | null>(null)
  const finished = useRef(false)
  const onUndo = useRef(opts.onUndo)
  onUndo.current = opts.onUndo

  useEffect(() => {
    let live = true
    const t = createTracker(bookId)
    tracker.current = t
    setState({ initial: null, ready: false })

    void openBook(bookId).then(r => {
      if (!live) return
      finished.current = r.position?.finished ?? false
      setState({ initial: r.position, ready: true })
      const previous = r.previous
      if (r.jumped && previous) {
        toast('Vuelto a la posición de tu otro dispositivo', {
          label: 'Deshacer',
          run: () => {
            void savePosition(bookId, { location: previous.location, progress: previous.progress, finished: previous.finished }).then(() => {
              scheduleFlush()
              onUndo.current?.(previous)
            })
          },
        })
      }
    })

    // On a phone, leaving the app is how most sittings end, and the system may discard it without warning.
    const leaving = () => { void t.checkpoint().then(() => flushNow({ keepalive: true })) }
    const hidden = () => { if (document.visibilityState === 'hidden') leaving() }
    document.addEventListener('visibilitychange', hidden)
    window.addEventListener('pagehide', leaving)
    return () => {
      live = false
      document.removeEventListener('visibilitychange', hidden)
      window.removeEventListener('pagehide', leaving)
      void t.stop().then(() => flushNow())
    }
  }, [bookId])

  const report = useCallback(async (location: string, progress: number) => {
    tracker.current?.activity(progress)
    // Once finished, a book stays finished until the reader says otherwise on its page.
    if (progress >= END) finished.current = true
    else if (!finished.current) finished.current = (await getPosition(bookId))?.finished ?? false
    await savePosition(bookId, { location, progress, finished: finished.current })
    scheduleFlush()
  }, [bookId])

  return { ...state, report }
}
