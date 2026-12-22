import { afterEach, expect, test, vi } from 'vitest'
const speech = vi.hoisted(() => ({ speak: vi.fn(), stop: vi.fn(async () => {}) }))
vi.mock('@capacitor-community/text-to-speech', () => ({
  // Capacitor's plugins answer to any name, `then` included: handing one to a promise hangs it for ever.
  TextToSpeech: new Proxy(speech, { get: (t: any, k) => t[k] ?? (() => { throw new Error(`${String(k)} is not implemented`) }) }),
}))
import { createAloud, voiceFor } from './aloud'

const html = (b: string) => new DOMParser().parseFromString(`<body>${b}</body>`, 'text/html')
function book(...chapters: string[]) {
  let index = 0
  let doc = html(chapters[0])
  return {
    contents: () => ({ index, doc }),
    next: () => (index + 1 < chapters.length ? index + 1 : null),
    open: vi.fn(async (i: number) => { index = i; doc = html(chapters[i]) }),
    show: vi.fn(), clear: vi.fn(),
  }
}
const said = () => speech.speak.mock.calls.map(c => c[0].text)
afterEach(() => { speech.speak.mockReset() })

test('reads sentence after sentence, moves on to the next chapter, and stops at the end of the book', async () => {
  speech.speak.mockResolvedValue(undefined)
  const b = book('<p>Uno. Dos.</p>', '<img>', '<p>Tres.</p>')
  const states: string[] = []
  await createAloud(b, { lang: 'es', rate: () => 1.25, onState: s => states.push(s) }).start()
  expect(said()).toEqual(['Uno.', 'Dos.', 'Tres.'])
  expect(speech.speak.mock.calls[0][0]).toMatchObject({ lang: 'es-ES', rate: 1.25 })
  expect(b.show).toHaveBeenCalledTimes(3)
  expect(states).toEqual(['playing', 'off'])
})

test('pausing stops at once and resuming repeats the sentence that was cut', async () => {
  const waiting: (() => void)[] = []
  speech.speak.mockImplementation(() => new Promise<void>(r => waiting.push(r)))
  const a = createAloud(book('<p>Uno. Dos. Tres.</p>'), { lang: 'es', rate: () => 1, onState: () => {} })
  void a.start()
  await vi.waitFor(() => expect(waiting).toHaveLength(1))
  waiting[0]()
  await vi.waitFor(() => expect(said()).toEqual(['Uno.', 'Dos.']))
  a.pause()
  waiting[1]() // some systems report a cut sentence as finished
  await new Promise(r => setTimeout(r, 20))
  expect(said()).toEqual(['Uno.', 'Dos.'])
  void a.resume()
  await vi.waitFor(() => expect(said()).toEqual(['Uno.', 'Dos.', 'Dos.']))
  a.stop()
})

test('the timer can end the reading with the chapter', async () => {
  speech.speak.mockResolvedValue(undefined)
  const a = createAloud(book('<p>Uno.</p>', '<p>Dos.</p>'), { lang: 'es', rate: () => 1, onState: () => {} })
  a.sleep('chapter')
  await a.start()
  expect(said()).toEqual(['Uno.'])
})

test('without a voice it stops and says so, instead of racing through the book in silence', async () => {
  speech.speak.mockRejectedValue(new Error('no voice'))
  const states: string[] = []
  await createAloud(book('<p>Uno. Dos.</p>'), { lang: 'es', rate: () => 1, onState: s => states.push(s) }).start()
  expect(states).toEqual(['playing', 'failed'])
})

test('book languages become voices', () => {
  expect([voiceFor('es'), voiceFor('en'), voiceFor('es-MX'), voiceFor('ca'), voiceFor('')]).toEqual(['es-ES', 'en-US', 'es-MX', 'ca-ES', 'es-ES'])
})
