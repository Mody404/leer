import { sentences } from './text'

export type AloudState = 'off' | 'playing' | 'paused' | 'failed'
export type Sleep = null | 'chapter' | number // minutes
/** What reading aloud needs from the open book. */
export interface AloudBook {
  contents(): { index: number; doc: Document } | null
  /** The chapter after the current one. */
  next(): number | null
  open(index: number): Promise<unknown>
  /** Mark the sentence being said and bring it into view. */
  show(range: Range): void
  clear(): void
}

const REGION: Record<string, string> = { es: 'ES', en: 'US', ca: 'ES', gl: 'ES', eu: 'ES', fr: 'FR', de: 'DE', it: 'IT', pt: 'PT', nl: 'NL', pl: 'PL', ro: 'RO', ru: 'RU', ja: 'JP', zh: 'CN' }
export function voiceFor(lang: string): string {
  const tag = lang.trim().replace('_', '-')
  if (!tag) return 'es-ES'
  if (tag.includes('-')) return tag
  const l = tag.toLowerCase()
  return REGION[l] ? `${l}-${REGION[l]}` : l
}

export function createAloud(book: AloudBook, o: { lang: string; rate(): number; onState(s: AloudState): void }) {
  let turn = 0 // whoever holds the latest number may speak
  let current: Range | undefined
  let state: AloudState = 'off'
  let until: Sleep = null
  let deadline = Infinity
  const lang = voiceFor(o.lang)
  // The module, never the plugin itself: a plugin answers to `then`, and a promise would wait on it for ever.
  const engine = () => import('@capacitor-community/text-to-speech')
  const set = (s: AloudState) => { if (s !== state) o.onState((state = s)) }
  const hush = () => { turn++; void engine().then(m => m.TextToSpeech.stop()).catch(() => {}) }
  const end = (s: AloudState) => { current = undefined; book.clear(); set(s) }

  async function run(from?: Range) {
    const mine = ++turn
    set('playing')
    const { TextToSpeech: tts } = await engine()
    for (;;) {
      const here = book.contents()
      if (mine !== turn) return
      if (!here) return end('off')
      for (const s of sentences(here.doc, o.lang, from)) {
        if (Date.now() >= deadline) return end('off')
        current = s.range
        book.show(s.range)
        try {
          await tts.speak({ text: s.text, lang, rate: o.rate(), category: 'playback' })
        } catch {
          if (mine === turn) end('failed')
          return
        }
        if (mine !== turn) return
      }
      from = undefined
      const next = until === 'chapter' ? null : book.next()
      if (next === null) return end('off')
      await book.open(next)
      if (mine !== turn) return
    }
  }

  return {
    start: (from?: Range) => run(from),
    pause() { hush(); set('paused') },
    resume: () => run(current),
    stop() { hush(); end('off') },
    sleep(s: Sleep) { until = s; deadline = typeof s === 'number' ? Date.now() + s * 60_000 : Infinity },
    get state() { return state },
  }
}
