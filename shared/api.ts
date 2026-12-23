export type Role = 'admin' | 'user'
export type BookFormat = 'epub' | 'pdf'
export type Status = 'all' | 'in-progress' | 'not-started' | 'finished'
export type Sort = 'title' | 'author' | 'added'
export interface User { id: number; username: string; role: Role }
export interface BookSummary {
  id: string; title: string; authors: string[]; category: string; series?: string
  format: BookFormat; addedAt: number; progress?: number; finished?: boolean
  /** Changes when the cover does. */
  coverV?: number
  /** When this person last read it. */
  readAt?: number
  /** There is a summary of it. */
  about?: true
}
export interface BookDetail extends BookSummary { description?: string; language?: string; year?: string; sizeBytes: number }
/** `can`: what this server does with a list that earlier ones did not. */
export interface Page<T> { items: T[]; total: number; page: number; can?: string[] }
export interface Position { location: string; progress: number; updatedAt: number; finished: boolean }
export const HIGHLIGHT_COLORS = ['amarillo', 'verde', 'azul', 'rosa'] as const
export type HighlightColor = (typeof HIGHLIGHT_COLORS)[number]
/** A marked place. With a colour it is a highlight: `location` is then a stretch of text, and `text` what it says. */
export interface Bookmark {
  id: string; bookId: string; location: string; label: string; createdAt: number
  color?: HighlightColor; text?: string; note?: string
}
export interface ReadingSession {
  id: string; bookId: string; day: string; startedAt: number; endedAt: number
  seconds: number; progressFrom: number; progressTo: number
}
export type Period = 'week' | 'month' | 'year'
export interface Recap {
  period: Period; from: string; to: string; seconds: number; daysRead: string[]; streakDays: number
  booksFinished: BookSummary[]; topAuthors: { name: string; seconds: number }[]; topCategories: { name: string; seconds: number }[]
  /** The book with most reading time in the period. */
  topBook: { id: string; title: string; seconds: number } | null
}
export interface AdminUser extends User { active: boolean; createdAt: number; lastSeenAt: number | null; finishedCount: number }
export interface Category { name: string; count: number }
export interface Home { continueReading: BookSummary[]; recentlyAdded: BookSummary[] }
export interface ScanResult { added: number; updated: number; missing: number }
export const PAGE_SIZE = 60

/** A book or a whole series someone would like the library to have. */
export interface BookRequest {
  id: string; kind: 'book' | 'series'; title: string; authors: string[]; status: 'pending' | 'done' | 'refused'; createdAt: number
  year?: number; cover?: string; note?: string; reply?: string; bookId?: string
  /** Only for whoever runs the server. */
  username?: string
}
export interface Review { userId: number; username: string; stars: number; text: string; updatedAt: number; mine: boolean; removed?: boolean; book?: BookSummary }
export type ReportKind = 'broken' | 'wrong' | 'details' | 'cover' | 'other'
export interface Report { id: string; kind: ReportKind; note?: string; status: 'pending' | 'done' | 'refused'; reply?: string; createdAt: number; book?: BookSummary; username?: string }
/** A book as whoever runs the library sees it. */
export interface ManagedBook extends BookDetail { state: 'visible' | 'hidden' | 'missing'; edited: boolean; sent: boolean; newFile: boolean; hasCover: boolean; path: string; fault?: string; reports: number; readers: number }
export interface Overview {
  books: number; epub: number; pdf: number; hidden: number; missing: number; noCover: number; edited: number; sent: number; faults: number
  noAuthor: number; noAbout: number; noYear: number; noCategory: number; unread: number; repeated: number
  bytes: number; freeBytes: number; users: number; activeUsers: number; secondsWeek: number
  requests: number; reports: number; reviews: number
  lastBackup?: string; check: { running: boolean; done: number; total: number; at?: number }
  /** What was read each of the last days, among everyone. Those without reading are not there. */
  days: { day: string; seconds: number; readers: number; books: number }[]
  popular: { book: BookSummary; readers: number }[]
}
export interface Device { id: string; device?: string; createdAt: number; usedAt?: number; current: boolean }
export interface Recommendation { id: string; from: string; book: BookSummary; note?: string; createdAt: number }
/** A series with some of its books and not the ones in between. */
export interface Gap { name: string; authors: string[]; have: number[]; missing: number[]; book?: BookSummary }
