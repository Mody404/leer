import { existsSync, mkdirSync, renameSync, rmSync, statSync, writeFileSync } from 'node:fs'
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

/** Each cover has its own: one being made while the cover changes does not pass for that of the new one. */
const thumbFile = (dataDir: string, id: string, version: number, width: number) => join(dataDir, 'thumbs', version ? `${id}-v${version}-${width}.jpg` : `${id}-${width}.jpg`)
/** Those of the cover there was before this one. Without a version they are also those of earlier servers. */
export function forgetThumbs(dataDir: string, id: string, version: number) {
  for (const v of new Set([0, Math.max(0, version - 1), version])) for (const w of [240, 480]) rmSync(thumbFile(dataDir, id, v, w), { force: true })
}
/** When the first of them was made; 0 when there is none. */
export function thumbMade(dataDir: string, id: string, version: number): number {
  const at = [240, 480].flatMap(w => { const s = statSync(thumbFile(dataDir, id, version, w), { throwIfNoEntry: false }); return s ? [s.mtimeMs] : [] })
  return at.length ? Math.min(...at) : 0
}

/** Returns the JPEG thumbnail, creating and caching it on first use. Null when the source is not a usable image. */
export async function thumbnail(dataDir: string, bookId: string, version: number, width: 240 | 480, source: () => string | null): Promise<Buffer | null> {
  const dir = join(dataDir, 'thumbs')
  const file = thumbFile(dataDir, bookId, version, width)
  if (existsSync(file)) return readFile(file)
  const src = source()
  if (!src) return null
  return slot(async () => {
    if (existsSync(file)) return readFile(file)
    let buf: Buffer
    try { buf = await sharp(src).rotate().resize({ width, withoutEnlargement: true }).jpeg({ quality: 78, mozjpeg: true }).toBuffer() } catch { return null }
    // With the disk full it is shown all the same, only not kept.
    const tmp = `${file}.${process.pid}.${Date.now()}.tmp`
    try { mkdirSync(dir, { recursive: true }); writeFileSync(tmp, buf); renameSync(tmp, file) } catch { rmSync(tmp, { force: true }) }
    return buf
  })
}
