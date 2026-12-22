// Writes the app icon and start-up picture into the iOS project from deploy/art/icon.svg.
// The results are committed; run again only when the icon changes:  node deploy/ios-art.mjs
import { createRequire } from 'node:module'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = join(dirname(fileURLToPath(import.meta.url)), '..')
const sharp = createRequire(join(root, 'server/package.json'))('sharp')
const svg = join(root, 'deploy/art/icon.svg')
const assets = join(root, 'app/ios/App/App/Assets.xcassets')
const BG = '#F2F1EE'
const icon = size => sharp(svg, { density: 72 * size / 368 * 4 }).resize(size, size).flatten({ background: BG }) // Apple refuses icons with transparency

await icon(1024).png({ compressionLevel: 9 }).toFile(join(assets, 'AppIcon.appiconset/AppIcon-512@2x.png'))
const mark = await icon(560).png().toBuffer()
for (const n of ['', '-1', '-2']) {
  await sharp({ create: { width: 2732, height: 2732, channels: 3, background: BG } })
    .composite([{ input: mark, gravity: 'centre' }]).png({ compressionLevel: 9, palette: true }).toFile(join(assets, `Splash.imageset/splash-2732x2732${n}.png`))
}
console.log('Icono y pantalla de inicio de iOS escritos')
