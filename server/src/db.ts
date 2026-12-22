import Database from 'better-sqlite3'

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
  return db
}
