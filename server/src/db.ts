import { mkdirSync, readdirSync, renameSync, rmSync, statSync, unlinkSync } from 'node:fs'
import { join } from 'node:path'
import Database from 'better-sqlite3'
import { sortKeys } from './order'

const MIGRATIONS = [`
create table users (
  id integer primary key,
  username text not null unique collate nocase,
  pass_hash text not null,
  role text not null check (role in ('admin','user')),
  active integer not null default 1,
  created_at integer not null,
  last_seen_at integer
);
create table sessions (
  token_hash text primary key,
  user_id integer not null references users(id) on delete cascade,
  created_at integer not null,
  expires_at integer not null
);
create index sessions_user on sessions(user_id);
create table books (
  id text primary key,
  path text not null unique,
  category text not null,
  title text not null,
  authors text not null,
  author_sort text not null,
  series text,
  description text,
  language text,
  year text,
  format text not null check (format in ('epub','pdf')),
  size_bytes integer not null,
  has_cover integer not null default 0,
  added_at integer not null,
  missing integer not null default 0
);
create index books_category on books(category);
create index books_added on books(added_at);
create virtual table books_fts using fts5(title, authors, series, tokenize = 'unicode61 remove_diacritics 2');
create table progress (
  user_id integer not null references users(id) on delete cascade,
  book_id text not null,
  location text not null,
  progress real not null,
  updated_at integer not null,
  finished integer not null default 0,
  finished_at integer,
  primary key (user_id, book_id)
);
create table bookmarks (
  id text primary key,
  user_id integer not null references users(id) on delete cascade,
  book_id text not null,
  location text not null,
  label text not null,
  created_at integer not null
);
create index bookmarks_user_book on bookmarks(user_id, book_id);
create table reading_sessions (
  id text primary key,
  user_id integer not null references users(id) on delete cascade,
  book_id text not null,
  day text not null,
  started_at integer not null,
  ended_at integer not null,
  seconds integer not null,
  progress_from real not null,
  progress_to real not null
);
create index reading_sessions_user_day on reading_sessions(user_id, day);
create table settings (
  user_id integer primary key references users(id) on delete cascade,
  json text not null,
  updated_at integer not null
);
`, `
create table meta (key text primary key, value text not null);
`, `
alter table bookmarks add column color text;
alter table bookmarks add column text text;
alter table bookmarks add column note text;
`, `
create table requests (
  id text primary key,
  user_id integer not null references users(id) on delete cascade,
  kind text not null check (kind in ('book','series')),
  title text not null,
  authors text not null,
  year integer,
  cover text,
  note text,
  status text not null check (status in ('pending','done','refused')),
  reply text,
  book_id text,
  created_at integer not null,
  updated_at integer not null
);
create index requests_user on requests(user_id);
create table own (
  user_id integer primary key references users(id) on delete cascade,
  json text not null,
  version integer not null,
  updated_at integer not null
);
create table recommendations (
  id text primary key,
  from_user integer not null references users(id) on delete cascade,
  to_user integer not null references users(id) on delete cascade,
  book_id text not null,
  note text,
  created_at integer not null
);
create index recommendations_to on recommendations(to_user);
`, `
alter table books add column cover_v integer not null default 0;
create table edits (
  book_id text primary key,
  fields text not null default '{}',
  original text not null,
  hidden integer not null default 0,
  file text,
  updated_at integer not null
);
create table reviews (
  user_id integer not null references users(id) on delete cascade,
  book_id text not null,
  stars integer not null check (stars between 0 and 5),
  text text not null,
  created_at integer not null,
  updated_at integer not null,
  removed integer not null default 0,
  primary key (user_id, book_id)
);
create index reviews_book on reviews(book_id);
create table reports (
  id text primary key,
  user_id integer not null references users(id) on delete cascade,
  book_id text not null,
  kind text not null check (kind in ('broken','wrong','details','cover','other')),
  note text,
  status text not null check (status in ('pending','done','refused')),
  reply text,
  created_at integer not null,
  updated_at integer not null
);
create index reports_user on reports(user_id);
create table faults (book_id text primary key, reason text not null, found_at integer not null);
create table codes (
  code_hash text primary key,
  user_id integer not null references users(id) on delete cascade,
  invite integer not null default 0,
  created_at integer not null,
  expires_at integer not null
);
create table admin_log (
  id integer primary key,
  user_id integer references users(id) on delete set null,
  action text not null,
  detail text not null,
  at integer not null
);
`, `
alter table books add column own_cover integer not null default 0;
update books set own_cover = 1 where cover_v > 0;
create index books_title on books(title collate nocase, id);
create index progress_book on progress(book_id);
create index reports_book on reports(book_id);
create index reading_sessions_started on reading_sessions(started_at);
alter table sessions add column device text;
alter table sessions add column used_at integer;
create table batches (
  id integer primary key,
  fields text not null,
  before text not null,
  at integer not null
);
`, `
alter table books add column sort_title text not null default '';
alter table books add column sort_author text not null default '';
drop index books_title;
drop index books_category;
drop index books_added;
create index books_by_title on books(sort_title, title, id, missing);
create index books_by_author on books(sort_author, sort_title, id, missing);
create index books_by_added on books(added_at desc, sort_title, id, missing);
create index books_by_category on books(category, missing, sort_title, title, id);
create index books_by_series on books(series) where series is not null;
create index books_same on books(sort_title, sort_author, missing);
drop index reading_sessions_user_day;
create index reading_sessions_user_day on reading_sessions(user_id, day, book_id, seconds);
drop index reading_sessions_started;
create index reading_sessions_started on reading_sessions(started_at, day, user_id, book_id, seconds);
`, `
create table if not exists finds (
  book_id text primary key,
  state text not null check (state in ('found','none','no')),
  description text,
  year text,
  cover integer not null default 0,
  source text,
  at integer not null
);
create table if not exists apart (sort_title text not null, sort_author text not null, primary key (sort_title, sort_author));
`, `
-- What each epub says of itself, by its file: it is opened once.
create table if not exists inside (
  book_id text primary key,
  path text not null,
  size integer not null,
  description text
);
`]

export function openDb(path: string): Database.Database {
  const db = new Database(path)
  db.pragma('journal_mode = WAL')
  db.pragma('foreign_keys = ON')
  const current = db.pragma('user_version', { simple: true }) as number
  for (let i = current; i < MIGRATIONS.length; i++) {
    db.transaction(() => {
      db.exec(MIGRATIONS[i])
      db.pragma(`user_version = ${i + 1}`)
    })()
  }
  settleOrder(db)
  return db
}
/** Every book knows its place in the order, also those written by an earlier version of the server. */
function settleOrder(db: Database.Database) {
  const late = (db.prepare('select id, title, author_sort, sort_title, sort_author from books').all() as any[])
    .flatMap(b => { const k = sortKeys(b); return k.sort_title === b.sort_title && k.sort_author === b.sort_author ? [] : [{ id: b.id, ...k }] })
  if (!late.length) return
  const put = db.prepare('update books set sort_title = @sort_title, sort_author = @sort_author where id = @id')
  db.transaction(() => { for (const b of late) put.run(b) })()
}

const KEEP = 14
const COPY = /^leer-\d{4}-\d{2}-\d{2}\.sqlite$/
export const backups = (folder: string): string[] => { try { return readdirSync(folder).filter(f => COPY.test(f)).sort().reverse() } catch { return [] } }
const copying = new WeakMap<Database.Database, Promise<string>>()
/** One a day; the last fourteen are kept. Whoever asks while one is being made gets that one. */
export function backup(db: Database.Database, folder: string): Promise<string> {
  const now = copying.get(db)
  if (now) return now
  const work = copy(db, folder).finally(() => copying.delete(db))
  copying.set(db, work)
  return work
}
async function copy(db: Database.Database, folder: string): Promise<string> {
  mkdirSync(folder, { recursive: true })
  // Left behind by one that was cut short. A day is more than any takes.
  for (const f of readdirSync(folder)) if (f.endsWith('.nueva')) { try { if (statSync(join(folder, f)).mtimeMs < Date.now() - 86_400_000) unlinkSync(join(folder, f)) } catch { /* gone already */ } }
  const name = `leer-${new Date().toISOString().slice(0, 10)}.sqlite`
  // Beside the one there may be: a copy that stops halfway must not pass for a good one, nor take its place.
  const file = join(folder, name), fresh = `${file}.${process.pid}.nueva`
  try { await db.backup(fresh); renameSync(fresh, file) } catch (e) { try { rmSync(fresh, { force: true }) } catch { /* it was not ours */ } throw e }
  for (const f of backups(folder).slice(KEEP)) unlinkSync(join(folder, f))
  return name
}
