import { describe, expect, test } from 'vitest'
import { cleanText, describeBook } from './describe'

const d = (folder: string, meta: Record<string, unknown> = {}) => describeBook(folder, meta)

describe('cleanText', () => {
  test('repairs text that was decoded with the wrong alphabet', () => {
    expect(cleanText('El ladrÃ³n de rostros')).toBe('El ladrón de rostros')
    expect(cleanText('NiÃ±a Â¿quÃ©?')).toBe('Niña ¿qué?')
  })
  test('leaves correct text alone, including real accents', () => {
    expect(cleanText('Canción de Ámbar')).toBe('Canción de Ámbar')
    expect(cleanText('São Paulo Ã')).toBe('São Paulo Ã')
  })
  test('drops invisible hyphens and trims', () => {
    expect(cleanText('  Mart­in  ')).toBe('Martin')
  })
})

describe('describeBook: the folder name "Título (Serie N) Autor" is the clean source when the author can be found in it', () => {
  test('a marketing title is replaced by the one in the folder name', () => {
    expect(d('Vestigios de amor Amanda Mariel', { title: 'Vestigios de amor (Spanish Edition)', authors: ['Amanda Mariel'] }))
      .toMatchObject({ title: 'Vestigios de amor', authors: ['Amanda Mariel'], series: null })
    expect(d('Hell gate (Crónicas de la cripta 2) Seren Beil', { title: 'HELL GATE edición ilustrada: UN ROMANCE OSCURO enemies to lovers', authors: ['BEIL, SEREN'] }))
      .toMatchObject({ title: 'Hell gate', authors: ['Seren Beil'], series: 'Crónicas de la cripta 2' })
  })
  test('"Apellido, Nombre" and "Apellido_ Nombre" are matched and shown as in the folder', () => {
    expect(d('Las huellas del fuego (Lottie Parker 14) Patricia Gibney', { title: '(Inspectora Lottie Parker 14) Las huellas del fuego(c.1)', authors: ['Gibney_ Patricia'], series: ['Inspectora Lottie Parker #14'] }))
      .toMatchObject({ title: 'Las huellas del fuego', authors: ['Patricia Gibney'], series: 'Inspectora Lottie Parker #14' })
    expect(d('Teníamos que volver a coincidir Valentina Gala', { title: 'x', authors: ['Gala, Valentina'] }))
      .toMatchObject({ title: 'Teníamos que volver a coincidir', authors: ['Valentina Gala'] })
  })
  test('a damaged author name still matches, and the folder spelling wins', () => {
    expect(d('El ladrón de rostros (Inspectora Ane Cestero 3) Ibon Martín', { title: '(Ane Cestero 03) El ladrÃ³n de rostros', authors: ['MartA­n_ Ibon'] }))
      .toMatchObject({ title: 'El ladrón de rostros', authors: ['Ibon Martín'], series: 'Inspectora Ane Cestero 3' })
    expect(d('La chica de las magdalenas Noelia Rodriguez', { title: 'La chica de las magdalenas (Spanish Edition)', authors: ['Noelia Rodríguez'] }))
      .toMatchObject({ title: 'La chica de las magdalenas', authors: ['Noelia Rodriguez'] })
  })
  test('other authors are kept; a second spelling of the same person is not', () => {
    expect(d('La obsesión del demonio (Prometheus 1) Scarlett O’Connor', { title: 'x', authors: ["Scarlett O'Connor", 'Lune Noir'] }).authors)
      .toEqual(['Scarlett O’Connor', 'Lune Noir'])
    expect(d('La Santera Zarah Kjølaas', { title: 'La Santera: Amor, fe, traición (Spanish Edition)', authors: ['Kjolaas, Zarah Cathrine', 'Kjølaas, Zarah'] }))
      .toMatchObject({ title: 'La Santera', authors: ['Zarah Kjølaas'] })
  })
  test('when the metadata "author" is not in the folder name but the folder has a series in brackets, the folder is believed', () => {
    expect(d('El quinto testigo (Mickey Haller 4) Michael Connelly', { title: 'El quinto testigo (bolsillo)', authors: ['Misterio'] }))
      .toMatchObject({ title: 'El quinto testigo', authors: ['Michael Connelly'], series: 'Mickey Haller 4' })
  })
  test('initials and several-word names', () => {
    expect(d('El show de las marionetas (Washington Poe 1) M. W. Craven', { title: 'El show de las marionetas', authors: ['M. W. Craven'] }))
      .toMatchObject({ title: 'El show de las marionetas', authors: ['M. W. Craven'], series: 'Washington Poe 1' })
    expect(d('La venganza del Apostol (La reconquista 7) Isabel San Sebastian', { title: 'La venganza del apóstol', authors: ['Isabel San Sebastián'] }))
      .toMatchObject({ authors: ['Isabel San Sebastian'], series: 'La reconquista 7' })
  })
})

describe('describeBook: when the folder cannot be split, the metadata is used, tidied', () => {
  test('edition tags are removed from titles and capital-letter names are calmed', () => {
    expect(d('carpeta-rara', { title: '¡El lío de mi vida! (Spanish Edition)', authors: ['BAKER, ARIADNA'] }))
      .toMatchObject({ title: '¡El lío de mi vida!', authors: ['Ariadna Baker'] })
  })
  test('the metadata author is kept as it is when nothing better is known', () => {
    expect(d('El ruido bajo la piel Miquel Valls', { title: 'El ruido bajo la piel', authors: ['Ficción'] }))
      .toMatchObject({ title: 'El ruido bajo la piel', authors: ['Ficción'] })
    expect(d('Quijote', { title: 'Don Quijóte', authors: ['Cervantes, Miguel de'], series: ['Caballerías'] }))
      .toMatchObject({ title: 'Don Quijóte', authors: ['Miguel de Cervantes'], series: 'Caballerías' })
  })
  test('no metadata at all: the folder name is the title, and brackets + trailing words give series and author', () => {
    expect(d('Suelto')).toMatchObject({ title: 'Suelto', authors: [], series: null })
    expect(d('Mareas (Trilogía del mar 2) Luis Vega')).toMatchObject({ title: 'Mareas', authors: ['Luis Vega'], series: 'Trilogía del mar 2' })
  })
  test('never returns an empty title', () => {
    expect(d('Ana Ruiz', { title: '', authors: ['Ana Ruiz'] }).title).toBe('Ana Ruiz')
    expect(d('(Serie 1) Ana Ruiz', { authors: ['Ana Ruiz'] }).title).toBe('(Serie 1) Ana Ruiz')
  })
  test('the words to search by include both the folder name and the original title', () => {
    const b = d('Hell gate (Crónicas de la cripta 2) Seren Beil', { title: 'HELL GATE edición ilustrada', authors: ['BEIL, SEREN'] })
    expect(b.searchTitle).toContain('Hell gate')
    expect(b.searchTitle).toContain('edición ilustrada')
  })
})
