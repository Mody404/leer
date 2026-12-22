import { describe, expect, test } from 'vitest'
import { findIn, footLine, isNoteRef, noteText, notesAsText, sentences } from './text'
import type { Bookmark } from '../../../shared/api'

const doc = (body: string) => new DOMParser().parseFromString(`<html><body>${body}</body></html>`, 'text/html')
const texts = (d: Document, from?: Range) => sentences(d, 'es', from).map(s => s.text)

describe('sentences to read aloud', () => {
  test('one per sentence, in order, across inline tags, never joining two paragraphs', () => {
    expect(texts(doc('<h1>Uno</h1><p>La <i>luz</i> del faro. ¿Quién la ve?</p><p>Nadie</p>'))).toEqual(['Uno', 'La luz del faro.', '¿Quién la ve?', 'Nadie'])
  })
  test('each carries the stretch of the page it comes from', () => {
    const s = sentences(doc('<p>La <i>luz</i> del faro. Se apaga.</p>'), 'es')
    expect(s.map(x => x.range.toString().trim())).toEqual(['La luz del faro.', 'Se apaga.'])
  })
  test('blank paragraphs, scripts and hidden text are skipped', () => {
    expect(texts(doc('<p>&nbsp; </p><script>x()</script><style>a{}</style><p hidden>no</p><p>Sí</p>'))).toEqual(['Sí'])
  })
  test('starts at the sentence that contains the given place', () => {
    const d = doc('<p>Primera. Segunda frase. Tercera.</p>')
    const r = d.createRange()
    r.setStart(d.querySelector('p')!.firstChild!, 14)
    expect(texts(d, r)).toEqual(['Segunda frase.', 'Tercera.'])
  })
})

describe('footnotes', () => {
  const link = (html: string) => doc(html).querySelector('a')!
  test('a small number, a superscript or a declared note is a note; a chapter link is not', () => {
    expect(isNoteRef(link('<sup><a href="n.xhtml#n1">1</a></sup>'))).toBe(true)
    expect(isNoteRef(link('<a href="n.xhtml#n1">[12]</a>'))).toBe(true)
    expect(isNoteRef(link('<a href="n.xhtml#n1" role="doc-noteref">nota</a>'))).toBe(true)
    expect(isNoteRef(link('<a href="c2.xhtml#x">Capítulo 2</a>'))).toBe(false)
    expect(isNoteRef(link('<a href="c2.xhtml">2</a>'))).toBe(false)
  })
  test('the note is read without its own number link', () => {
    const d = doc('<p><a id="n1" href="c1.xhtml#r1">1</a> Véase el <b>mapa</b>. <a href="c1.xhtml#r1">↩</a></p><p>otra</p>')
    expect(noteText(d.getElementById('n1'))).toBe('Véase el mapa.')
  })
  test('a link that lands on a chapter is not shown as a note', () => {
    const d = doc('<section id="s"><h2>Tres</h2><p>texto</p></section><h2 id="h">4</h2>')
    expect(noteText(d.getElementById('s'))).toBeNull()
    expect(noteText(d.getElementById('h'))).toBeNull()
    expect(noteText(null)).toBeNull()
  })
})

test('the line at the foot of the page', () => {
  expect(footLine({ page: 3, pages: 12, minutes: 4.2 })).toBe('3 de 12 · 4 min para acabar el capítulo')
  expect(footLine({ page: 12, pages: 12, minutes: 0.2 })).toBe('12 de 12 · última página del capítulo')
  expect(footLine({ page: 1, pages: 1, minutes: 90 })).toBe('')
  expect(footLine({ page: 2, pages: 40, minutes: 75 })).toBe('2 de 40 · 1 h 15 min para acabar el capítulo')
})

test('highlights are shared as plain text, with their notes', () => {
  const h = (text: string, label: string, note = ''): Bookmark => ({ id: text, bookId: 'b', location: 'x', label, createdAt: 1, color: 'verde', text, note })
  expect(notesAsText({ title: 'El faro', authors: ['Ana Ruiz'] }, [h('La luz', 'Uno', 'bonito'), h('El mar', 'Uno'), h('La sal', 'Dos')]))
    .toBe('El faro\nAna Ruiz\n\nUno\n\n«La luz»\nNota: bonito\n\n«El mar»\n\nDos\n\n«La sal»\n')
})

test('searching a page ignores accents and capitals, and shows what surrounds each match', () => {
  expect(findIn('El  FARO cruzó la bahía. Un faro.', 'faro')).toEqual([
    { pre: 'El ', match: 'FARO', post: ' cruzó la bahía. Un faro.' }, { pre: 'El FARO cruzó la bahía. Un ', match: 'faro', post: '.' }])
  expect(findIn('la bahía', 'bahia')).toEqual([{ pre: 'la ', match: 'bahía', post: '' }])
  expect(findIn('nada', '  ')).toEqual([])
})
