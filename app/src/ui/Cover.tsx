import { useEffect, useState } from 'react'
import { fetchCoverData } from '../api/client'
import { db } from '../db/db'

const COLORS = ['#7E4A42', '#4C6159', '#55555A', '#4B5F73', '#5F6B52', '#6B5C70', '#84705A', '#75525B', '#4F566E']
const MAX_CACHED = 300
const urls = new Map<string, string>() // "id-width" → object URL, oldest first

export function coverColor(bookId: string): string {
  let h = 0
  for (let i = 0; i < bookId.length; i++) h = (h * 31 + bookId.charCodeAt(i)) >>> 0
  return COLORS[h % COLORS.length]
}

function remember(key: string, data: ArrayBuffer): string {
  const url = URL.createObjectURL(new Blob([data], { type: 'image/jpeg' }))
  urls.set(key, url)
  if (urls.size > MAX_CACHED) {
    const [oldest, oldUrl] = urls.entries().next().value as [string, string]
    urls.delete(oldest)
    URL.revokeObjectURL(oldUrl)
  }
  return url
}

async function load(bookId: string, w: 240 | 480): Promise<string | null> {
  const key = `${bookId}-${w}`
  const hit = urls.get(key) ?? urls.get(`${bookId}-480`)
  if (hit) return hit
  try {
    return remember(key, await fetchCoverData(bookId, w))
  } catch {
    const saved = await db.covers.get(bookId).catch(() => undefined)
    return saved ? remember(`${bookId}-480`, saved.data) : null
  }
}

/** A book cover. Until (or unless) the image arrives, a quiet coloured block with the title. */
export function Cover({ bookId, title, author, width }: { bookId: string; title: string; author?: string; width: number }) {
  const w = width > 150 ? 480 : 240
  const [src, setSrc] = useState<string | null>(() => urls.get(`${bookId}-${w}`) ?? null)
  useEffect(() => {
    let live = true
    setSrc(urls.get(`${bookId}-${w}`) ?? null)
    void load(bookId, w).then(u => { if (live) setSrc(u) })
    return () => { live = false }
  }, [bookId, w])

  const big = width >= 90
  const style = {
    width, height: Math.round(width * 1.5), backgroundColor: coverColor(bookId),
    padding: big ? '14px 12px' : '9px 8px',
  }
  return (
    <div className="cover" role="img" aria-label={title} style={style}>
      {src ? <img src={src} alt="" decoding="async" /> : (
        <>
          <span className="frame" />
          <span className="t" style={{ fontSize: Math.max(8, Math.round(width / 7.5)) }}>{title}</span>
          {big && author ? <span className="a">{author}</span> : <span />}
        </>
      )}
    </div>
  )
}
