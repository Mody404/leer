export type Role = 'admin' | 'user'
export type BookFormat = 'epub' | 'pdf'
export type Status = 'all' | 'in-progress' | 'not-started' | 'finished'
export type Sort = 'title' | 'author' | 'added'
export interface User { id: number; username: string; role: Role }
export interface BookSummary {
  id: string; title: string; authors: string[]; category: string; series?: string
  format: BookFormat; addedAt: number; progress?: number; finished?: boolean
}
export interface BookDetail extends BookSummary { description?: string; language?: string; year?: string; sizeBytes: number }
export interface Page<T> { items: T[]; total: number; page: number }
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
