import { existsSync, mkdirSync, renameSync, writeFileSync } from 'node:fs'
import { readFile } from 'node:fs/promises'
import { join } from 'node:path'
import sharp from 'sharp'

let running = 0
const waiting: (() => void)[] = []
async function slot<T>(fn: () => Promise<T>): Promise<T> {
  if (running >= 2) await new Promise<void>(r => waiting.push(r))
  running++
  try { return await fn() } finally {
    running--
    waiting.shift()?.()
  }
}

/** Returns the JPEG thumbnail, creating and caching it on first use. Null when the source is not a usable image. */
export async function thumbnail(dataDir: string, bookId: string, width: 240 | 480, source: () => string | null): Promise<Buffer | null> {
  const dir = join(dataDir, 'thumbs')
  const file = join(dir, `${bookId}-${width}.jpg`)
  if (existsSync(file)) return readFile(file)
  const src = source()
  if (!src) return null
  return slot(async () => {
    if (existsSync(file)) return readFile(file)
    try {
      mkdirSync(dir, { recursive: true })
      const tmp = `${file}.${process.pid}.${Date.now()}.tmp`
      const buf = await sharp(src).rotate().resize({ width, withoutEnlargement: true }).jpeg({ quality: 78, mozjpeg: true }).toBuffer()
      writeFileSync(tmp, buf)
      renameSync(tmp, file)
      return buf
    } catch {
      return null
    }
  })
}
