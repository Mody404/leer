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
// The same drawing in other colours: the paper, the cover, the ears (with the eyes and the tail) and the pages. The app shows them in Aspecto (AppearanceView.swift).
const USUAL = ['#FFC933', '#2446D8', '#FF8FB8', '#FFFFFF']
const LOOKS = { AppIcon: USUAL, IconoNoche: ['#14133A', '#6F8AFF', '#FF8FB8', '#FFFFFF'], IconoCartel: ['#FF6647', '#FFFFFF', '#1B1A4B', '#FFC933'], IconoPapel: ['#FFFFFF', '#111111', '#9A9A9A', '#FFFFFF'] }
for (const [name, to] of Object.entries(LOOKS)) {
  const own = drawing.replace(/#[0-9A-F]{6}/g, c => to[USUAL.indexOf(c)] ?? c)
  await sharp(Buffer.from(own), { density: 288 }).resize(1024, 1024).flatten({ background: to[0] }).png({ compressionLevel: 9 }).toFile(join(assets, `${name}.appiconset/icon.png`)) // Apple refuses icons with transparency
}
console.log('Iconos de iOS escritos')
