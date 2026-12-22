import Dexie, { type Table } from 'dexie'
import type { BookDetail, BookFormat, Bookmark } from '../../../shared/api'
import { serverTag } from '../api/server'
import { currentUser } from '../api/session'

export interface PositionRow { bookId: string; location: string; progress: number; updatedAt: number; finished: boolean; dirty: 0 | 1 }
// Book bytes are kept as ArrayBuffer: Blobs in IndexedDB are unreliable on some iOS versions.
export interface FileRow { bookId: string; format: BookFormat; data: ArrayBuffer; sizeBytes: number; savedAt: number }
export interface BookRow extends BookDetail { cachedAt: number }
export interface OutboxRow { id: string; kind: 'session' | 'bookmark-put' | 'bookmark-delete'; payload: unknown; createdAt: number }
export interface CoverRow { bookId: string; data: ArrayBuffer }
export interface KvRow { key: string; value: unknown }

/** Downloaded books: they belong to the device, whoever is signed in. One set per server. */
class DeviceDb extends Dexie {
  files!: Table<FileRow, string>
  books!: Table<BookRow, string>
  covers!: Table<CoverRow, string>
  constructor(tag: string) {
    super(`leer-device${tag}`)
    this.version(1).stores({ files: 'bookId', books: 'id', covers: 'bookId' })
  }
}

/** What one person has read and has yet to send. Never shared between accounts on a device. */
class PersonDb extends Dexie {
  positions!: Table<PositionRow, string>
  outbox!: Table<OutboxRow, string>
  bookmarks!: Table<Bookmark, string>
  kv!: Table<KvRow, string>
  constructor(owner: string) {
    super(`leer-u${owner}`)
    this.version(1).stores({ positions: 'bookId, dirty', outbox: 'id, createdAt', bookmarks: 'id, bookId', kv: 'key' })
  }
}

const LAST = 'leer.lastUser'
const devices = new Map<string, DeviceDb>()
const people = new Map<string, PersonDb>()

/**
 * Whose reading data is in use: the signed-in user, or, when the session has expired mid-read,
 * whoever was signed in last, so that what they read meanwhile is still theirs.
 * User numbers repeat from one server to another, so the server is part of it.
 */
export function storageOwner(): string {
  const user = currentUser(), tag = serverTag(), last = LAST + tag
  if (user) {
    if (localStorage.getItem(last) !== String(user.id)) localStorage.setItem(last, String(user.id))
    return user.id + tag
  }
  return (Number(localStorage.getItem(last)) || 0) + tag
}

function device(): DeviceDb {
  const tag = serverTag()
  let d = devices.get(tag)
  if (!d) devices.set(tag, (d = new DeviceDb(tag)))
  return d
}

function person(): PersonDb {
  const id = storageOwner()
  let p = people.get(id)
  if (!p) people.set(id, (p = new PersonDb(id)))
  return p
}

export const db = {
  get files() { return device().files },
  get books() { return device().books },
  get covers() { return device().covers },
  get positions() { return person().positions },
  get outbox() { return person().outbox },
  get bookmarks() { return person().bookmarks },
  get kv() { return person().kv },
  /** A transaction over the signed-in person's tables. */
  transaction<T>(mode: 'rw' | 'r', ...rest: [...Table<any, any>[], () => Promise<T>]): Promise<T> {
    return (person().transaction as any)(mode, ...rest)
  },
}

export async function kvGet<T>(key: string): Promise<T | undefined> {
  return (await db.kv.get(key))?.value as T | undefined
}
export async function kvSet(key: string, value: unknown) {
  await db.kv.put({ key, value })
}
