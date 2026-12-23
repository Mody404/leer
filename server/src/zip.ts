import { closeSync, fstatSync, openSync, readSync } from 'node:fs'
import { inflateRawSync } from 'node:zlib'

interface Entry { name: string; method: number; packed: number; size: number; at: number }
const MOST = 40 * 1_048_576

/** Reads single files out of a zip without unpacking the rest. Throws when it is not whole. */
export class Zip {
  private fd: number
  readonly entries = new Map<string, Entry>()
  constructor(file: string) {
    this.fd = openSync(file, 'r')
    try { this.index() } catch (e) { this.close(); throw e }
  }
  close() { closeSync(this.fd) }

  private bytes(at: number, n: number): Buffer {
    const b = Buffer.alloc(n)
    if (at < 0 || readSync(this.fd, b, 0, n, at) !== n) throw new Error('incompleto')
    return b
  }
  private index() {
    const size = fstatSync(this.fd).size
    const n = Math.min(size, 65_557), tail = this.bytes(size - n, n)
    const end = tail.lastIndexOf(Buffer.from([0x50, 0x4b, 5, 6]))
    if (end < 0 || end + 22 > n) throw new Error('incompleto')
    const length = tail.readUInt32LE(end + 12), start = tail.readUInt32LE(end + 16)
    if (start + length > size || length > MOST) throw new Error('incompleto')
    const dir = this.bytes(start, length)
    for (let i = 0; i + 46 <= length && dir.readUInt32LE(i) === 0x02014b50;) {
      const name = dir.readUInt16LE(i + 28), rest = dir.readUInt16LE(i + 30) + dir.readUInt16LE(i + 32)
      const e = { name: dir.toString('utf8', i + 46, i + 46 + name), method: dir.readUInt16LE(i + 10), packed: dir.readUInt32LE(i + 20), size: dir.readUInt32LE(i + 24), at: dir.readUInt32LE(i + 42) }
      this.entries.set(e.name, e)
      i += 46 + name + rest
    }
  }
  read(name: string, most = MOST): Buffer {
    const e = this.entries.get(name)
    if (!e) throw new Error(`falta ${name}`)
    if (e.size > most || e.packed > most) throw new Error('demasiado grande')
    const head = this.bytes(e.at, 30)
    if (head.readUInt32LE(0) !== 0x04034b50) throw new Error('incompleto')
    const data = this.bytes(e.at + 30 + head.readUInt16LE(26) + head.readUInt16LE(28), e.packed)
    if (e.method === 0) return data
    if (e.method !== 8) throw new Error('compresión desconocida')
    return inflateRawSync(data, { maxOutputLength: most })
  }
}
