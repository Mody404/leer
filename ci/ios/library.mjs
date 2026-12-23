// Makes a tiny library for the iPhone and iPad test:  node ci/ios/library.mjs <dir>
//   El faro            Ana Ruiz    three chapters, an image and a footnote
//   La costa 1, 2, 3   Ana Ruiz    a series, for what to read next
//   El largo invierno  Luis Vega   long chapters of plain text, justified and hyphenated, for how pages are filled
//   Zarzal, Zócalo     Eva Sanz    volumes 1 and 3 of a series, for the one that is missing
//   Apuntes de marea   Marta Gil   a PDF with an index
import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { crc32 } from 'node:zlib'

const out = process.argv[2]

function zip(files) {
  const parts = [], central = []
  let at = 0
  for (const [name, text] of files) {
    const n = Buffer.from(name), d = Buffer.from(text), h = Buffer.alloc(26)
    h.writeUInt16LE(20, 0); h.writeUInt32LE(crc32(d), 10); h.writeUInt32LE(d.length, 14); h.writeUInt32LE(d.length, 18); h.writeUInt16LE(n.length, 22)
    parts.push(Buffer.from('PK\x03\x04', 'latin1'), h, n, d)
    const c = Buffer.alloc(14)
    c.writeUInt32LE(at, 10)
    central.push(Buffer.from('PK\x01\x02\x14\x00', 'latin1'), h, c, n)
    at += 30 + n.length + d.length
  }
  const dir = Buffer.concat(central), end = Buffer.alloc(18)
  end.writeUInt16LE(files.length, 4); end.writeUInt16LE(files.length, 6); end.writeUInt32LE(dir.length, 8); end.writeUInt32LE(at, 12)
  return Buffer.concat([...parts, dir, Buffer.from('PK\x05\x06', 'latin1'), end])
}

const xhtml = (title, body, css) => `<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" lang="es" xml:lang="es"><head><title>${title}</title>${css ? '<link rel="stylesheet" type="text/css" href="estilo.css"/>' : ''}</head><body>${body}</body></html>`
/** An epub 3 with its index. `chapters` are [title, html]; `extra` are files outside the reading order or at its end: [name, type, content, inOrder]. */
function epub({ id, title, author, about, chapters, extra = [], css }) {
  const files = [...extra, ...(css ? [['estilo.css', 'text/css', css]] : [])]
  return zip([
    ['mimetype', 'application/epub+zip'],
    ['META-INF/container.xml', '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="b.opf" media-type="application/oebps-package+xml"/></rootfiles></container>'],
    ['b.opf', `<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="i"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="i">${id}</dc:identifier><dc:title>${title}</dc:title><dc:language>es</dc:language><dc:creator>${author}</dc:creator>${about ? `<dc:description>${about}</dc:description>` : ''}<meta property="dcterms:modified">2026-01-01T00:00:00Z</meta></metadata><manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>${chapters.map((_, i) => `<item id="c${i}" href="c${i}.xhtml" media-type="application/xhtml+xml"/>`).join('')}${files.map(([name, type]) => `<item id="${name.split('.')[0]}" href="${name}" media-type="${type}"/>`).join('')}</manifest><spine>${chapters.map((_, i) => `<itemref idref="c${i}"/>`).join('')}${files.filter(f => f[3]).map(([name]) => `<itemref idref="${name.split('.')[0]}"/>`).join('')}</spine></package>`],
    ['nav.xhtml', `<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Índice</title></head><body><nav epub:type="toc"><ol>${chapters.map(([t], i) => `<li><a href="c${i}.xhtml">${t}</a></li>`).join('')}</ol></nav></body></html>`],
    ...chapters.map(([t, body], i) => [`c${i}.xhtml`, xhtml(t, `<h1>${t}</h1>${body}`, css)]),
    ...files.map(([name, , content]) => [name, content]),
  ])
}

const NAMES = ['uno', 'dos', 'tres']
const EXTRA = '<p>El mapa del puerto<a epub:type="noteref" href="notas.xhtml#n1"><sup>1</sup></a> estaba en la pared.</p><p><img src="mapa.svg" alt="Mapa" style="width:60%"/></p>'
const paragraphs = (n, of, text) => Array.from({ length: n }, (_, i) => `<p>Párrafo ${i + 1} del capítulo ${of}. ${text(i)}</p>`).join('')
const faro = epub({
  id: 'faro', title: 'El faro', author: 'Ana Ruiz',
  chapters: NAMES.map(n => [`Capítulo ${n}`, (n === 'uno' ? EXTRA : '') + paragraphs(24, n, () => 'La luz del faro cruzaba la bahía cada doce segundos y Clara contaba las vueltas mientras el viento movía las barcas amarradas junto al muelle viejo.')]),
  extra: [
    ['notas.xhtml', 'application/xhtml+xml', xhtml('Notas', '<aside epub:type="footnote" id="n1"><p><a href="c0.xhtml">1</a> Dibujado a mano en 1912.</p></aside>'), true],
    ['mapa.svg', 'image/svg+xml', '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 200" width="300" height="200"><rect width="300" height="200" fill="#cdd8dc"/><path d="M0 140q80-60 150-20t150-40v120H0z" fill="#9baa90"/><circle cx="210" cy="70" r="9" fill="#1c1c1a"/></svg>'],
  ],
})
const costa = (title, n, author = 'Ana Ruiz') => epub({ id: `${author}-${n}`, title, author, about: `La marea deja a la vista algo que el pueblo llevaba años sin mirar. Tomo ${n} de una historia de mar, familia y secretos.`, chapters: NAMES.slice(0, 2).map(c => [`Capítulo ${c}`, paragraphs(12, c, () => 'Nadie en el pueblo recordaba una marea tan baja, ni las piedras que dejó a la vista.')]) })

// Sentences of different lengths and long words, so that lines end in every possible way and many words are split.
const SNOW = [
  'La administración desaconsejaba los desplazamientos innecesarios, pero los comerciantes continuaban abriendo.',
  'Nevaba.',
  'El ferrocarril transportaba extraordinariamente despacio a los supervivientes de la tormenta, envueltos en mantas que olían a humedad y a desinfectante.',
  'Bartolomé, desacostumbrado a las conversaciones, respondía con monosílabos.',
  'Desde el observatorio meteorológico telefoneaban puntualmente cada mediodía, aunque las comunicaciones se interrumpían constantemente.',
  'Nadie quiso creerlo hasta que amaneció.',
  'Una responsabilidad incomprensible, probablemente inmerecida, había recaído sobre los más jóvenes del internado.',
]
const invierno = epub({
  id: 'invierno', title: 'El largo invierno', author: 'Luis Vega',
  about: 'Un internado de montaña queda aislado por la nieve, y los alumnos mayores tienen que decidir quién sale a buscar ayuda.',
  // Without blank space between paragraphs, as printed novels do: every line is the same height.
  css: 'body{margin:0}h1{font-size:1.4em;margin:0 0 1em}p{margin:0;text-indent:1.4em;text-align:justify;-webkit-hyphens:auto;hyphens:auto}',
  chapters: NAMES.map((n, c) => [`Capítulo ${n}`, paragraphs(90, n, i => Array.from({ length: 2 + (i * 5 + c) % 6 }, (_, k) => SNOW[(i * 3 + k * 2 + c) % SNOW.length]).join(' '))]),
})

function pdf(pages) {
  const objs = ['<< /Type /Catalog /Pages 2 0 R >>', `<< /Type /Pages /Count ${pages} /Kids [${Array.from({ length: pages }, (_, i) => `${4 + i * 2} 0 R`).join(' ')}] >>`, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>']
  for (let i = 1; i <= pages; i++) {
    const s = `BT /F1 44 Tf 60 640 Td (Pagina ${i}) Tj ET 0.36 0.41 0.33 rg 60 300 475 260 re f`
    objs.push(`<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R >> >> /Contents ${objs.length + 2} 0 R >>`, `<< /Length ${s.length} >>\nstream\n${s}\nendstream`)
  }
  // An index with two entries.
  const root = objs.length + 1
  objs.push(`<< /Type /Outlines /First ${root + 1} 0 R /Last ${root + 2} 0 R /Count 2 >>`,
    `<< /Title (Primera parte) /Parent ${root} 0 R /Next ${root + 2} 0 R /Dest [4 0 R /Fit] >>`,
    `<< /Title (Segunda parte) /Parent ${root} 0 R /Prev ${root + 1} 0 R /Dest [${4 + 6 * 2} 0 R /Fit] >>`)
  objs[0] = `<< /Type /Catalog /Pages 2 0 R /Outlines ${root} 0 R >>`
  let body = '%PDF-1.4\n'
  const at = objs.map((o, i) => { const p = body.length; body += `${i + 1} 0 obj\n${o}\nendobj\n`; return p })
  const x = body.length
  return Buffer.from(`${body}xref\n0 ${objs.length + 1}\n0000000000 65535 f \n${at.map(p => `${String(p).padStart(10, '0')} 00000 n \n`).join('')}trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n${x}\n%%EOF`, 'latin1')
}

for (const [folder, file, data, title, author, series] of [
  ['Novela/El faro Ana Ruiz', 'El faro.epub', faro, 'El faro', 'Ana Ruiz'],
  // Named like the real ones: the volume is part of the name of the series.
  ['Novela/Marea baja (La costa 1) Ana Ruiz', 'Marea baja.epub', costa('Marea baja', 1), 'Marea baja', 'Ana Ruiz', 'La costa #1'],
  ['Novela/Mar de fondo (La costa 2) Ana Ruiz', 'Mar de fondo.epub', costa('Mar de fondo', 2), 'Mar de fondo', 'Ana Ruiz', 'La costa #2'],
  ['2025/Bajamar (La costa 3) Ana Ruiz', 'Bajamar.epub', costa('Bajamar', 3), 'Bajamar', 'Ana Ruiz'],
  ['Novela/El largo invierno Luis Vega', 'El largo invierno.epub', invierno, 'El largo invierno', 'Luis Vega'],
  ['Novela/Zarzal (Inspectora Vidal 1) Eva Sanz', 'Zarzal.epub', costa('Zarzal', 1, 'Eva Sanz'), 'Zarzal', 'Eva Sanz', 'Inspectora Vidal #1'],
  ['Novela/Zócalo (Inspectora Vidal 3) Eva Sanz', 'Zócalo.epub', costa('Zócalo', 3, 'Eva Sanz'), 'Zócalo', 'Eva Sanz', 'Inspectora Vidal #3'],
  ['Ciencia/Apuntes de marea Marta Gil', 'Apuntes.pdf', pdf(12), 'Apuntes de marea', 'Marta Gil'],
]) {
  const p = join(out, folder)
  mkdirSync(p, { recursive: true })
  writeFileSync(join(p, file), data)
  writeFileSync(join(p, 'metadata.json'), JSON.stringify({ title, authors: [author], language: 'es', ...(series ? { series: [series] } : {}) }))
}
