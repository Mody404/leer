import type { Bookmark } from '../../../shared/api'

export interface Sentence { text: string; range: Range }
const BLOCK = 'p,li,h1,h2,h3,h4,h5,h6,blockquote,dd,dt,figcaption,caption,td,th,pre,div,section,article,aside,body'
const SKIP = 'script,style,rt,rp,[hidden],[aria-hidden="true"]'

function split(text: string, lang: string): { index: number; segment: string }[] {
  const Segmenter = (Intl as any).Segmenter
  if (Segmenter) {
    try { return [...new Segmenter(lang || undefined, { granularity: 'sentence' }).segment(text)] } catch { /* a language tag it does not know */ }
  }
  return [...text.matchAll(/[^.!?…]+[.!?…]*["»”’)]*\s*/g)].map(m => ({ index: m.index!, segment: m[0] }))
}

/** What there is to read aloud in a chapter, sentence by sentence, from `from` onwards. */
export function sentences(doc: Document, lang: string, from?: Range): Sentence[] {
  const blocks: { el: Element; nodes: Text[] }[] = []
  const walker = doc.createTreeWalker(doc.body, 4 /* text */)
  for (let n = walker.nextNode() as Text | null; n; n = walker.nextNode() as Text | null) {
    const parent = n.parentElement
    if (!parent || parent.closest(SKIP)) continue
    const el = parent.closest(BLOCK) ?? doc.body
    const last = blocks[blocks.length - 1]
    if (last?.el === el) last.nodes.push(n)
    else blocks.push({ el, nodes: [n] })
  }
  const out: Sentence[] = []
  for (const { nodes } of blocks) {
    const text = nodes.map(n => n.data).join('')
    if (!text.trim()) continue
    const place = (offset: number): [Text, number] => {
      let at = 0
      for (const n of nodes) {
        if (offset <= at + n.length) return [n, offset - at]
        at += n.length
      }
      const last = nodes[nodes.length - 1]
      return [last, last.length]
    }
    for (const { index, segment } of split(text, lang)) {
      const said = segment.replace(/\s+/g, ' ').trim()
      if (!/[\p{L}\p{N}]/u.test(said)) continue
      const range = doc.createRange()
      const lead = segment.length - segment.trimStart().length
      range.setStart(...place(index + lead))
      range.setEnd(...place(index + segment.trimEnd().length))
      if (from && range.comparePoint(from.startContainer, from.startOffset) > 0) continue
      out.push({ text: said, range })
    }
  }
  return out
}

const MARKER = /^[[(]?\s*(\d{1,4}|\*{1,3}|[a-z†‡§])\s*[\])]?\.?$/i
const typeOf = (el: Element) => `${el.getAttribute('epub:type') ?? el.getAttributeNS('http://www.idpf.org/2007/ops', 'type') ?? ''} ${el.getAttribute('role') ?? ''}`

/** Whether a link is a call to a footnote rather than a way to somewhere else in the book. */
export function isNoteRef(a: Element): boolean {
  if (/noteref/.test(typeOf(a))) return true
  if (!a.getAttribute('href')?.includes('#')) return false
  const text = (a.textContent ?? '').trim()
  return MARKER.test(text) || (text.length <= 6 && !!(a.closest('sup') || a.querySelector('sup')))
}

/** The words of the note a link points at, or null if what is there is not a note. */
export function noteText(target: Element | null): string | null {
  if (!target) return null
  const whole = /note/.test(typeOf(target)) || target.matches('li,p,aside,dd,div,section,td')
  const box = whole ? target : target.closest('li,p,aside,dd,div,td') ?? target
  if (box.closest('h1,h2,h3,h4,h5,h6') || box.querySelector('h1,h2,h3,h4,h5,h6')) return null
  const copy = box.cloneNode(true) as Element
  for (const a of copy.querySelectorAll('a')) if (MARKER.test((a.textContent ?? '').trim()) || /^[↩↑←⏎^\s\ufe0e]*$/.test(a.textContent ?? '')) a.remove()
  let text = (copy.textContent ?? '').replace(/\s+/g, ' ').trim()
  if (!text && box.nextElementSibling?.matches('p,dd')) text = (box.nextElementSibling.textContent ?? '').replace(/\s+/g, ' ').trim()
  return text && text.length <= 4000 ? text : null
}

export interface Match { pre: string; match: string; post: string }
/** Every place a text contains `query`, whatever the accents and capitals. */
export function findIn(text: string, query: string): Match[] {
  const fold = (c: string) => c.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase()
  const flat = text.replace(/\s+/g, ' ')
  let plain = ''
  const at: number[] = [] // where each letter of `plain` is in `flat`
  for (let i = 0; i < flat.length; i++) for (const c of fold(flat[i])) { plain += c; at.push(i) }
  const wanted = [...query.replace(/\s+/g, ' ').trim()].map(fold).join('')
  const out: Match[] = []
  if (!wanted) return out
  for (let i = plain.indexOf(wanted); i >= 0; i = plain.indexOf(wanted, i + wanted.length)) {
    const from = at[i], to = at[i + wanted.length - 1] + 1
    out.push({ pre: flat.slice(Math.max(0, from - 40), from), match: flat.slice(from, to), post: flat.slice(to, to + 60) })
  }
  return out
}

/** "3 de 12 · 4 min para acabar el capítulo" */
export function footLine({ page, pages, minutes }: { page: number; pages: number; minutes: number }): string {
  if (!(pages > 1) || page < 1 || page > pages) return ''
  if (page === pages) return `${page} de ${pages} · última página del capítulo`
  const m = Math.max(1, Math.round(minutes))
  const time = m < 60 ? `${m} min` : `${Math.floor(m / 60)} h${m % 60 ? ` ${m % 60} min` : ''}`
  return `${page} de ${pages} · ${time} para acabar el capítulo`
}

export function notesAsText(book: { title: string; authors: string[] }, highlights: Bookmark[]): string {
  let out = `${book.title}\n${book.authors.join(', ')}\n`
  let chapter: string | null = null
  for (const h of highlights) {
    if (h.label !== chapter) out += `\n${(chapter = h.label) || 'Sin capítulo'}\n`
    out += `\n«${h.text}»\n${h.note ? `Nota: ${h.note}\n` : ''}`
  }
  return out
}
