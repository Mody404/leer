import type { Bookmark, Position, ReadingSession } from '../../../shared/api'
import { ApiError, deleteBookmark, getProgress, postSessions, putBookmark, putProgress } from '../api/client'
import { db, kvGet, kvSet, storageOwner } from '../db/db'
import { resolve } from './resolve'
import { adoptRemote, getPosition, listDirty, markSynced } from './store'

const DELAY_MS = 5000
const OPEN_WAIT_MS = 4000
const SESSION_BATCH = 200 // the most the server takes at once

interface Replaced { previous: Position; adoptedAt: number }
const replacedKey = (bookId: string) => `replaced:${bookId}`

/** The server looked at it and said no: sending it again will never work. */
const refusedForGood = (e: unknown) => e instanceof ApiError && e.status >= 400 && e.status < 500 && e.status !== 408 && e.status !== 429
let timer: ReturnType<typeof setTimeout> | undefined
let running: Promise<void> | null = null
let again = false
let keep = false // a keepalive request must survive being merged into a running flush

/** Opens a book at the right place, comparing this device with the server. Never throws. */
export async function openBook(bookId: string): Promise<{ position: Position | null; jumped: boolean; previous: Position | null }> {
  const local = await getPosition(bookId)
  // A queued position may have lost to another device while the book was closed: say so now.
  const replaced = await kvGet<Replaced>(replacedKey(bookId)).catch(() => undefined)
  if (replaced) await db.kv.delete(replacedKey(bookId)).catch(() => {})
  const lost = replaced && local && local.updatedAt === replaced.adoptedAt ? replaced.previous : null
  const announce = (position: Position | null) =>
    lost && position && lost.location !== position.location ? { position, jumped: true, previous: lost } : { position, jumped: false, previous: null }

  let remote: Position | null
  try {
    // A connection that neither answers nor fails must not keep a book closed.
    remote = await Promise.race([
      getProgress(bookId),
      new Promise<never>((_, reject) => setTimeout(() => reject(new Error('timeout')), OPEN_WAIT_MS)),
    ])
  } catch {
    return announce(local)
  }
  const { winner, jumped } = resolve(local, remote)
  if (winner === 'remote' && remote) {
    await adoptRemote(bookId, remote)
    return jumped ? { position: remote, jumped, previous: lost ?? local } : announce(remote)
  }
  if (winner === 'local' && local && (!remote || local.updatedAt > remote.updatedAt)) scheduleFlush()
  return announce(local)
}

/** One upload, 5 seconds after the last change. */
export function scheduleFlush(): void {
  clearTimeout(timer)
  timer = setTimeout(() => { void flushNow() }, DELAY_MS)
}

async function flushPositions(keepalive: boolean, owner: string) {
  for (const { bookId, position } of await listDirty()) {
    if (storageOwner() !== owner) return false // someone else signed in: their token must not carry this
    try {
      const res = await putProgress(bookId, position, keepalive ? { keepalive: true } : {})
      if (res.ok) await markSynced(bookId, position.updatedAt)
      else {
        // The server has something newer. Adopt it unless the reader moved on meanwhile,
        // and remember the place that lost so the next open can offer the way back.
        const now = await getPosition(bookId)
        if (now && now.updatedAt === position.updatedAt) {
          if (resolve(position, res.server).jumped) {
            await kvSet(replacedKey(bookId), { previous: position, adoptedAt: res.server.updatedAt } satisfies Replaced)
          }
          await adoptRemote(bookId, res.server)
        }
      }
    } catch (e) {
      if (!refusedForGood(e)) return false // offline or signed out: everything stays queued
      await markSynced(bookId, position.updatedAt) // give this one up; the rest must not wait behind it
    }
  }
  return true
}

async function flushOutbox(owner: string) {
  const rows = await db.outbox.orderBy('createdAt').toArray()
  const sessions = rows.filter(r => r.kind === 'session')
  try {
    for (let i = 0; i < sessions.length; i += SESSION_BATCH) {
      if (storageOwner() !== owner) return
      const batch = sessions.slice(i, i + SESSION_BATCH)
      try {
        await postSessions(batch.map(r => r.payload as ReadingSession))
      } catch (e) {
        if (!refusedForGood(e)) throw e
      }
      await db.outbox.bulkDelete(batch.map(r => r.id))
    }
    for (const r of rows) {
      if (r.kind === 'session') continue
      if (storageOwner() !== owner) return
      try {
        if (r.kind === 'bookmark-put') await putBookmark(r.payload as Bookmark)
        else await deleteBookmark((r.payload as { id: string }).id)
      } catch (e) {
        if (!refusedForGood(e)) throw e
      }
      // Changed while it was being sent: the new version still has to go.
      await db.outbox.where('id').equals(r.id).and(now => now.createdAt === r.createdAt).delete()
    }
  } catch { /* offline or signed out: what is left stays queued, in order */ }
}

/** Sends everything pending. Safe to call at any time; never throws. */
export function flushNow(o: { keepalive?: boolean } = {}): Promise<void> {
  clearTimeout(timer)
  if (o.keepalive) keep = true
  if (running) {
    again = true
    return running
  }
  running = (async () => {
    try {
      do {
        again = false
        const keepalive = keep
        keep = false
        const owner = storageOwner()
        if (await flushPositions(keepalive, owner)) await flushOutbox(owner)
      } while (again)
    } catch { /* never let a sync failure surface */ } finally {
      running = null
    }
  })()
  return running
}

/** Sends pending changes when the connection returns and when the app goes to the background. */
export function startSync(): () => void {
  const online = () => { void flushNow() }
  const visibility = () => { if (document.visibilityState === 'hidden') void flushNow({ keepalive: true }) }
  window.addEventListener('online', online)
  document.addEventListener('visibilitychange', visibility)
  window.addEventListener('pagehide', visibility)
  void flushNow()
  return () => {
    window.removeEventListener('online', online)
    document.removeEventListener('visibilitychange', visibility)
    window.removeEventListener('pagehide', visibility)
  }
}

export function _resetSyncForTests() {
  clearTimeout(timer)
  running = null
  again = false
  keep = false
}
