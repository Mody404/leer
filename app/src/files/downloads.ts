import type { BookDetail } from '../../../shared/api'
import { fetchBookData, fetchCoverData, getBook } from '../api/client'
import { AuthError } from '../api/session'
import { db } from '../db/db'

export class DownloadError extends Error {
  constructor(public code: 'no-space' | 'network') { super(code) }
}

const MIME = { epub: 'application/epub+zip', pdf: 'application/pdf' } as const
const isQuota = (e: any): boolean => !!e && (e.name === 'QuotaExceededError' || isQuota(e.inner))
let askedToPersist = false

/** Saves a book on this device so it can be read without a connection. */
export async function download(bookId: string, onProgress?: (fraction: number) => void): Promise<void> {
  let book: BookDetail
  let data: ArrayBuffer
  try {
    book = await getBook(bookId)
    data = await fetchBookData(bookId, (received, total) => onProgress?.(total ? received / total : 0))
  } catch (e) {
    if (e instanceof AuthError) throw e
    throw new DownloadError('network')
  }
  try {
    await db.files.put({ bookId, format: book.format, data, sizeBytes: data.byteLength, savedAt: Date.now() })
    await db.books.put({ ...book, cachedAt: Date.now() })
  } catch (e) {
    await removeDownload(bookId).catch(() => {})
    throw new DownloadError(isQuota(e) ? 'no-space' : 'network')
  }
  try {
    await db.covers.put({ bookId, data: await fetchCoverData(bookId, 480) })
  } catch { /* a book without a cover is still a book */ }
  if (!askedToPersist) {
    askedToPersist = true
    void navigator.storage?.persist?.().catch(() => {})
  }
  onProgress?.(1)
}

export const isDownloaded = async (bookId: string) => (await db.files.where('bookId').equals(bookId).count()) > 0

export async function getBookBlob(bookId: string): Promise<Blob | null> {
  const row = await db.files.get(bookId)
  return row ? new Blob([row.data], { type: MIME[row.format] }) : null
}

export async function removeDownload(bookId: string): Promise<void> {
  await Promise.all([db.files.delete(bookId), db.books.delete(bookId), db.covers.delete(bookId)])
}

export async function listDownloads(): Promise<{ book: BookDetail; sizeBytes: number; savedAt: number }[]> {
  const files = await db.files.toArray()
  const out: { book: BookDetail; sizeBytes: number; savedAt: number }[] = []
  for (const f of files.sort((a, b) => b.savedAt - a.savedAt)) {
    const row = await db.books.get(f.bookId)
    if (!row) continue
    const { cachedAt: _cachedAt, ...book } = row
    out.push({ book, sizeBytes: f.sizeBytes, savedAt: f.savedAt })
  }
  return out
}
