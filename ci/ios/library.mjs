// Makes a tiny library (one epub, one PDF) for the iPhone and iPad test:  node ci/ios/library.mjs <dir>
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

const xhtml = (title, body) => `<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>${title}</title></head><body>${body}</body></html>`
const NAMES = ['uno', 'dos', 'tres']
const chapter = n => xhtml(`Capítulo ${n}`, `<h1>Capítulo ${n}</h1>` + Array.from({ length: 24 }, (_, i) =>
  `<p>Párrafo ${i + 1} del capítulo ${n}. La luz del faro cruzaba la bahía cada doce segundos y Clara contaba las vueltas mientras el viento movía las barcas amarradas junto al muelle viejo.</p>`).join(''))
const epub = zip([
  ['mimetype', 'application/epub+zip'],
  ['META-INF/container.xml', '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="b.opf" media-type="application/oebps-package+xml"/></rootfiles></container>'],
  ['b.opf', `<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="i"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="i">faro</dc:identifier><dc:title>El faro</dc:title><dc:language>es</dc:language><dc:creator>Ana Ruiz</dc:creator></metadata><manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>${NAMES.map((n, i) => `<item id="c${i}" href="c${i}.xhtml" media-type="application/xhtml+xml"/>`).join('')}</manifest><spine>${NAMES.map((_, i) => `<itemref idref="c${i}"/>`).join('')}</spine></package>`],
  ['nav.xhtml', `<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Índice</title></head><body><nav epub:type="toc"><ol>${NAMES.map((n, i) => `<li><a href="c${i}.xhtml">Capítulo ${n}</a></li>`).join('')}</ol></nav></body></html>`],
  ...NAMES.map((n, i) => [`c${i}.xhtml`, chapter(n)]),
])

function pdf(pages) {
  const objs = ['<< /Type /Catalog /Pages 2 0 R >>', `<< /Type /Pages /Count ${pages} /Kids [${Array.from({ length: pages }, (_, i) => `${4 + i * 2} 0 R`).join(' ')}] >>`, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>']
  for (let i = 1; i <= pages; i++) {
    const s = `BT /F1 44 Tf 60 640 Td (Pagina ${i}) Tj ET 0.36 0.41 0.33 rg 60 300 475 260 re f`
    objs.push(`<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R >> >> /Contents ${objs.length + 2} 0 R >>`, `<< /Length ${s.length} >>\nstream\n${s}\nendstream`)
  }
  let body = '%PDF-1.4\n'
  const at = objs.map((o, i) => { const p = body.length; body += `${i + 1} 0 obj\n${o}\nendobj\n`; return p })
  const x = body.length
  return Buffer.from(`${body}xref\n0 ${objs.length + 1}\n0000000000 65535 f \n${at.map(p => `${String(p).padStart(10, '0')} 00000 n \n`).join('')}trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n${x}\n%%EOF`, 'latin1')
}

for (const [folder, file, data, title, author] of [
  ['Novela/El faro Ana Ruiz', 'El faro.epub', epub, 'El faro', 'Ana Ruiz'],
  ['Ciencia/Apuntes de marea Marta Gil', 'Apuntes.pdf', pdf(12), 'Apuntes de marea', 'Marta Gil'],
]) {
  const p = join(out, folder)
  mkdirSync(p, { recursive: true })
  writeFileSync(join(p, file), data)
  writeFileSync(join(p, 'metadata.json'), JSON.stringify({ title, authors: [author], language: 'es' }))
}
