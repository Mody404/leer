// Writes the launcher icon and the start-up screen into the generated Android project.
// Run from deploy/build-apk.sh:  node deploy/android-art.mjs <app dir>
import { mkdirSync, readdirSync, rmSync } from 'node:fs'
import { createRequire } from 'node:module'
import { join, resolve } from 'node:path'

const app = resolve(process.argv[2] ?? 'app')
const sharp = createRequire(join(app, '..', 'server', 'package.json'))('sharp')
const res = join(app, 'android/app/src/main/res')
const icon = join(app, 'public/icon-512.png')
const BG = '#F2F1EE'

// One plain icon for every density; the template's layered icon would show its own artwork instead.
rmSync(join(res, 'mipmap-anydpi-v26'), { recursive: true, force: true })
for (const [dir, size] of [['mdpi', 48], ['hdpi', 72], ['xhdpi', 96], ['xxhdpi', 144], ['xxxhdpi', 192]]) {
  const out = join(res, `mipmap-${dir}`)
  mkdirSync(out, { recursive: true })
  for (const f of readdirSync(out)) if (f.startsWith('ic_launcher')) rmSync(join(out, f))
  const png = await sharp(icon).resize(size, size).png().toBuffer()
  await sharp(png).toFile(join(out, 'ic_launcher.png'))
  await sharp(png).toFile(join(out, 'ic_launcher_round.png'))
}

// Start-up screen: the icon on the app's background, replacing the template's.
for (const dir of readdirSync(res).filter(d => d.startsWith('drawable'))) {
  for (const f of readdirSync(join(res, dir)).filter(f => f === 'splash.png')) {
    const target = join(res, dir, f)
    const { width, height } = await sharp(target).metadata()
    const mark = await sharp(icon).resize(Math.round(Math.min(width, height) * 0.3)).png().toBuffer()
    const buf = await sharp({ create: { width, height, channels: 3, background: BG } }).composite([{ input: mark, gravity: 'centre' }]).png().toBuffer()
    await sharp(buf).toFile(target)
  }
}
console.log('Icono y pantalla de inicio escritos')
