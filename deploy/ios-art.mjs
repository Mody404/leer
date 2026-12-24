// Writes the app icons into the iOS project from deploy/art/icon.svg.
// The results are committed; run again only when the icon changes:  node deploy/ios-art.mjs
import { readFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = join(dirname(fileURLToPath(import.meta.url)), '..')
const sharp = createRequire(join(root, 'server/package.json'))('sharp')
const svg = join(root, 'deploy/art/icon.svg')
const assets = join(root, 'ios/Leer/Assets.xcassets')
const drawing = readFileSync(svg, 'utf8')
// The same drawing in other colours: the paper, the book and its flap. The first is the one of the drawing; the app shows them in Aspecto (AppearanceView.swift).
const LOOKS = { AppIcon: ['#F2F1EE', '#1C1C1A', '#9DAC93'], IconoNoche: ['#161615', '#ECEAE4', '#5C6955'], IconoSalvia: ['#5C6955', '#F2F1EE', '#1C1C1A'], IconoCartel: ['#F5C83B', '#141414', '#FF7A5C'], IconoPapel: ['#F5EEDF', '#8A5A2B', '#E9C48F'] }
for (const [name, to] of Object.entries(LOOKS)) {
  let n = 0
  const own = drawing.replace(/fill="#[0-9A-F]{6}"/g, () => `fill="${to[n++]}"`)
  if (n !== 3) throw new Error('El dibujo ha cambiado')
  await sharp(Buffer.from(own), { density: 288 }).resize(1024, 1024).flatten({ background: to[0] }).png({ compressionLevel: 9 }).toFile(join(assets, `${name}.appiconset/icon.png`)) // Apple refuses icons with transparency
}
console.log('Iconos de iOS escritos')
