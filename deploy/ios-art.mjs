// Writes the app icon into the iOS project from deploy/art/icon.svg.
// The results are committed; run again only when the icon changes:  node deploy/ios-art.mjs
import { createRequire } from 'node:module'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = join(dirname(fileURLToPath(import.meta.url)), '..')
const sharp = createRequire(join(root, 'server/package.json'))('sharp')
const svg = join(root, 'deploy/art/icon.svg')
const assets = join(root, 'ios/Leer/Assets.xcassets')
const BG = '#F2F1EE'
const icon = size => sharp(svg, { density: 72 * size / 368 * 4 }).resize(size, size).flatten({ background: BG }) // Apple refuses icons with transparency

await icon(1024).png({ compressionLevel: 9 }).toFile(join(assets, 'AppIcon.appiconset/icon.png'))
console.log('Icono de iOS escrito')
