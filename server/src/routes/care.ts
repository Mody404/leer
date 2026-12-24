import { existsSync, createReadStream, mkdirSync, readFileSync, rmSync } from 'node:fs'
import { join } from 'node:path'
import type { FastifyInstance } from 'fastify'
import sharp from 'sharp'
import { z } from 'zod'
import type { Gap, ManagedBook } from '../../../shared/api'
import type { Ctx } from '../app'
import { HttpError } from '../errors'
import { Busy, find, get } from '../finder'
import { first, HIDDEN, pageOf } from '../library'
import { swapped } from '../joined'
import { fold, placeOf } from '../titles'
import { summariesByIds } from './catalog'
import type { LibraryTools } from './library'

const Ids = z.array(z.string().max(64)).min(1).max(500)
const PARTS = ['description', 'year', 'cover'] as const
const Apply = z.object({ books: z.array(z.object({ id: z.string().max(64), parts: z.array(z.enum(PARTS)).min(1).optional() })).min(1).max(200) })
const Merge = z.object({ groups: z.array(z.object({ keep: z.string().max(64), drop: Ids })).min(1).max(200) })
const PAGE = 20, DAY = 86_400_000
/** Apple lets about twenty questions a minute through. */
const PACE = 3500, REST = 60_000, MOST_REFUSALS = 5
const NO_COVER = 'b.has_cover = 0 and b.own_cover = 0', NO_ABOUT = "coalesce(b.description, '') = ''", NO_YEAR = "coalesce(b.year, '') = ''"
/** Something was found, and the book still lacks it. */
const USEFUL = `b.missing = 0 and d.state = 'found' and ((d.cover = 1 and ${NO_COVER}) or (d.description is not null and ${NO_ABOUT}) or (d.year is not null and ${NO_YEAR}))`

export default function careRoutes(app: FastifyInstance, { db, auth, dataDir, ask }: Ctx, tools: LibraryTools) {
  const pre = { preHandler: auth.requireUser }, admin = { preHandler: auth.requireAdmin }
  const { log, correct, managedById, setCover, remember } = tools
  const reach = ask?.get ?? get, pace = ask?.pace ?? PACE, rest = ask?.rest ?? REST
  const folder = join(dataDir, 'hallados'), picture = (id: string) => join(folder, `${id}.jpg`)
  const count = (sql: string, ...a: unknown[]) => db.prepare(sql).pluck().get(...a) as number

  // ---- What the books lack

  const work = { running: false, done: 0, total: 0, found: 0, problem: undefined as string | undefined }
  let stopped = false
  /** Those with nothing found are asked about again after a season: catalogues grow. */
  const LACK = `from books b left join finds d on d.book_id = b.id where b.missing = 0 and b.authors <> '[]' and (${NO_COVER} or ${NO_ABOUT} or ${NO_YEAR}) and (d.book_id is null or (d.state = 'none' and d.at < ?))`
  const wait = (ms: number) => new Promise<void>(r => { const t = setTimeout(r, ms); t.unref?.() })
  async function lookAll() {
    // Those without a cover first: it is what shows most.
    const all = db.prepare(`select b.id ${LACK} order by (${NO_COVER}) desc, (${NO_ABOUT}) desc, b.sort_title`).pluck().all(Date.now() - 90 * DAY) as string[]
    Object.assign(work, { running: true, done: 0, total: all.length, found: 0, problem: undefined }); stopped = false
    const put = db.prepare(`insert into finds(book_id, state, description, year, cover, source, at) values (@id, @state, @description, @year, @cover, @source, @at)
      on conflict(book_id) do update set state = excluded.state, description = excluded.description, year = excluded.year, cover = excluded.cover, source = excluded.source, at = excluded.at`)
    let refused = 0
    try {
      for (let i = 0; i < all.length;) {
        if (stopped || !db.open) return
        const b = db.prepare(`select id, title, authors, language, (${NO_COVER}) as bare from books b where id = ? and missing = 0`).get(all[i]) as any
        if (b) {
          try {
            const f = await find({ ...b, authors: JSON.parse(b.authors) }, reach)
            const drawn = !!f?.cover && !!b.bare && await bring(b.id, f.cover)
            if (!db.open) return
            put.run({ id: b.id, state: f && (drawn || f.description || f.year) ? 'found' : 'none', description: f?.description ?? null, year: f?.year ?? null, cover: drawn ? 1 : 0, source: f?.source ?? null, at: Date.now() })
            if (count(`select count(*) from finds d join books b on b.id = d.book_id where b.id = ? and ${USEFUL}`, b.id)) work.found++
            refused = 0
          } catch (e) {
            if (!(e instanceof Busy)) { console.error('leer: buscar datos', e); put.run({ id: b.id, state: 'none', description: null, year: null, cover: 0, source: null, at: Date.now() }) } else {
              if (++refused >= MOST_REFUSALS) { work.problem = 'Los catálogos no contestan. Prueba dentro de un rato: seguirá por donde iba.'; return }
              await wait(rest); continue
            }
          }
        }
        i++; work.done = i
        if (i < all.length) await wait(pace)
      }
    } finally { work.running = false }
  }
  /** Only what is a picture, and big enough to look at. */
  async function bring(id: string, url: string): Promise<boolean> {
    let raw: Buffer
    try { raw = await reach(url, 12_582_912) } catch (e) { if (e instanceof Busy) throw e; return false }
    try {
      const m = await sharp(raw).metadata()
      if ((m.width ?? 0) < 180 || (m.height ?? 0) < 240) return false
      mkdirSync(folder, { recursive: true })
      await sharp(raw).rotate().resize({ width: 1000, height: 1500, fit: 'inside', withoutEnlargement: true }).flatten({ background: '#fff' }).jpeg({ quality: 88 }).toFile(picture(id))
      return true
    } catch { return false }
  }
  const state = () => ({
    running: work.running, done: work.done, total: work.total, found: work.found, ...(work.problem ? { problem: work.problem } : {}),
    waiting: count(`select count(*) from finds d join books b on b.id = d.book_id where ${USEFUL}`), toAsk: count(`select count(*) ${LACK}`, Date.now() - 90 * DAY),
  })
  app.get('/admin/finds', admin, async req => {
    const q = first(req.query), page = pageOf(q.page)
    const rows = db.prepare(`select b.id, d.description, d.year, d.source, (d.cover = 1 and ${NO_COVER}) as c, (d.description is not null and ${NO_ABOUT}) as a, (d.year is not null and ${NO_YEAR}) as y
      from finds d join books b on b.id = d.book_id where ${USEFUL} order by c desc, a desc, b.sort_title, b.id limit ? offset ?`).all(PAGE, page * PAGE) as any[]
    return { ...state(), page, items: rows.map(r => ({ book: managedById(r.id), source: r.source, ...(r.c ? { cover: true } : {}), ...(r.a ? { description: r.description } : {}), ...(r.y ? { year: r.year } : {}) })) }
  })
  app.get('/admin/finds/:id/cover', admin, async (req, reply) => {
    const id = (req.params as any).id
    if (!count('select count(*) from finds where book_id = ? and cover = 1', id) || !existsSync(picture(id))) throw new HttpError(404, 'No hay portada')
    return reply.header('content-type', 'image/jpeg').header('cache-control', 'private, no-cache').send(createReadStream(picture(id)))
  })
  app.post('/admin/finds/look', admin, async req => {
    // Asked for again before the last one had time to stop.
    if (work.running) stopped = false
    else { log(req, 'Buscar datos que faltan', ''); lookAll().catch(e => { work.problem = 'La búsqueda se ha parado.'; console.error('leer: buscar datos', e) }) }
    return state()
  })
  app.post('/admin/finds/stop', admin, async () => { stopped = true; return state() })
  /** Puts in each book what it lacks, and only that: nothing there was is written over. */
  app.post('/admin/finds/apply', admin, async req => {
    const { books } = Apply.parse(req.body), before: any[] = []
    for (const { id, parts = [...PARTS] } of new Map(books.map(b => [b.id, b])).values()) {
      const f = db.prepare(`select d.*, b.missing, (d.cover = 1 and ${NO_COVER}) as c, (d.description is not null and ${NO_ABOUT}) as a, (d.year is not null and ${NO_YEAR}) as y from finds d join books b on b.id = d.book_id where b.id = ? and ${USEFUL}`).get(id) as any
      if (!f) continue
      let coverV: number | undefined
      if (f.c && parts.includes('cover')) { try { coverV = await setCover(id, readFileSync(picture(id))) } catch (e) { console.error('leer: portada hallada', e) } }
      const fields = { ...(f.a && parts.includes('description') ? { description: f.description } : {}), ...(f.y && parts.includes('year') ? { year: f.year } : {}) }, keys = Object.keys(fields)
      if (!keys.length && coverV === undefined) continue
      db.transaction(() => {
        const r = db.prepare('select * from books where id = ?').get(id) as any
        if (!r) return
        const was = db.prepare('select fields from edits where book_id = ?').pluck().get(id) as string | undefined
        if (keys.length) correct(r, fields)
        before.push({ id, fields: JSON.parse(was ?? '{}'), missing: r.missing, keys, ...(coverV === undefined ? {} : { coverV }) })
        // What was left out on purpose is not offered again.
        db.prepare('update finds set description = case when ? then description end, year = case when ? then year end, cover = case when ? then cover else 0 end where book_id = ?')
          .run(+parts.includes('description'), +parts.includes('year'), +parts.includes('cover'), id)
      })()
    }
    if (!before.length) return { done: 0 }
    const undo = remember(['description', 'year'], before)
    log(req, 'Completar', String(before.length))
    return { done: before.length, undo }
  })
  app.post('/admin/finds/dismiss', admin, async req => {
    const { ids } = z.object({ ids: Ids }).parse(req.body)
    const no = db.prepare("update finds set state = 'no', cover = 0, description = null where book_id = ?")
    db.transaction(() => { for (const id of ids) no.run(id) })()
    for (const id of ids) if (count('select count(*) from finds where book_id = ?', id)) rmSync(picture(id), { force: true })
    return { ok: true }
  })

  // ---- The same book more than once

  const APART = 'not exists (select 1 from apart x where x.sort_title = b.sort_title and x.sort_author = b.sort_author)'
  const GROUPS = `from books b where b.missing = 0 and ${APART} group by b.sort_title, b.sort_author having count(*) > 1`
  app.get('/admin/repeated', admin, async req => {
    const page = pageOf(first(req.query).page)
    const all = db.prepare(`select b.sort_title as t, b.sort_author as a ${GROUPS} order by b.sort_title, b.sort_author limit ? offset ?`).all(PAGE, page * PAGE) as any[]
    return {
      page, total: count(`select count(*) from (select 1 ${GROUPS})`),
      groups: all.map(g => {
        const books = (db.prepare(`select b.id, (select count(*) from bookmarks m where m.book_id = b.id) as marks from books b where b.missing = 0 and b.sort_title = ? and b.sort_author = ? order by b.added_at, b.id`).all(g.t, g.a) as any[]).map(r => ({ ...managedById(r.id), marks: r.marks as number }))
        return { books, best: best(books) }
      }),
    }
  })
  /** The one worth keeping: what people have read and marked weighs most, then that it can be opened and is complete. */
  const best = (all: (ManagedBook & { marks: number })[]) => {
    const worth = (b: ManagedBook & { marks: number }) => [b.fault ? 0 : 1, b.marks ? 1 : 0, b.readers, b.marks, b.format === 'epub' ? 1 : 0, +b.hasCover + +!!b.description + +!!b.year + +!!b.series, b.sizeBytes]
    return [...all].sort((x, y) => { const a = worth(x), b = worth(y), i = a.findIndex((v, k) => v !== b[k]); return i < 0 ? 0 : b[i] - a[i] })[0].id
  }
  /** Puts the others away, and nobody loses how far they were. No file is touched, and it can be taken back. */
  app.post('/admin/repeated/merge', admin, async req => {
    const { groups } = Merge.parse(req.body), before: any[] = []
    const to = new Map<string, string>()
    let undo = 0
    db.transaction(() => {
      for (const { keep, drop } of groups) {
        const k = db.prepare('select * from books where id = ? and missing = 0').get(keep) as any, others = [...new Set(drop)].filter(id => id !== keep)
        if (!k || !others.length) throw new HttpError(409, 'Esas copias han cambiado. Vuelve a cargar la página.')
        const moved: [number, number][] = [], said: [number, number][] = []
        for (const id of others) {
          const r = db.prepare('select * from books where id = ? and missing = 0').get(id) as any
          if (!r || r.sort_title !== k.sort_title || r.sort_author !== k.sort_author) throw new HttpError(409, 'Esas copias han cambiado. Vuelve a cargar la página.')
          const was = db.prepare('select fields from edits where book_id = ?').pluck().get(id) as string | undefined
          correct(r, { hidden: true })
          to.set(id, keep)
          before.push({ id, fields: JSON.parse(was ?? '{}'), missing: 0, keys: ['hidden'], marks: db.prepare('update bookmarks set book_id = ? where book_id = ? returning id').pluck().all(keep, id), told: db.prepare('update recommendations set book_id = ? where book_id = ? returning id').pluck().all(keep, id) })
        }
        const marks = others.map(() => '?').join(',')
        // The exact place is of the other file: how far it was does for this one. Pages of a PDF are the same in both.
        for (const p of db.prepare(`select p.*, b.format from progress p join books b on b.id = p.book_id where p.book_id in (${marks}) and (p.progress > 0 or p.finished = 1) order by p.finished desc, p.updated_at desc`).all(...others) as any[]) {
          const mine = db.prepare('select progress, finished from progress where user_id = ? and book_id = ?').get(p.user_id, keep) as any
          if (mine && (mine.progress > 0 || mine.finished)) continue
          db.prepare(`insert into progress(user_id, book_id, location, progress, updated_at, finished, finished_at) values (?,?,?,?,?,?,?)
            on conflict(user_id, book_id) do update set location = excluded.location, progress = excluded.progress, updated_at = excluded.updated_at, finished = excluded.finished, finished_at = excluded.finished_at`)
            .run(p.user_id, keep, p.format === 'pdf' && k.format === 'pdf' ? p.location : '', p.progress, p.updated_at, p.finished, p.finished_at)
          moved.push([p.user_id, p.updated_at])
        }
        for (const v of db.prepare(`select * from reviews where book_id in (${marks}) order by updated_at desc`).all(...others) as any[]) {
          if (db.prepare('insert or ignore into reviews(user_id, book_id, stars, text, created_at, updated_at, removed) values (?,?,?,?,?,?,?)').run(v.user_id, keep, v.stars, v.text, v.created_at, v.updated_at, v.removed).changes) said.push([v.user_id, v.updated_at])
        }
        db.prepare(`update requests set book_id = ? where book_id in (${marks})`).run(keep, ...others)
        before.push({ id: keep, fields: {}, missing: 0, keys: [], moved, said })
      }
      // Their lists, opinions and plans, that name books too. The apps notice, as with what another device writes.
      for (const [id, k] of to) { let last = k; while (to.has(last) && to.get(last) !== id) last = to.get(last)!; to.set(id, last) }
      const owns: [number, number, string][] = [], stay = [...new Set(to.values())], CORE = ['id', 'title', 'authors', 'series', 'category', 'format', 'addedAt']
      for (const o of db.prepare('select user_id, version, json from own').all() as { user_id: number; version: number; json: string }[]) {
        if (![...to.keys()].some(id => o.json.includes(id))) continue
        const books = new Map(summariesByIds(db, o.user_id, stay).map(b => [b.id, Object.fromEntries(Object.entries(b).filter(([k]) => CORE.includes(k)))]))
        const now = swapped(JSON.parse(o.json), new Map([...to].flatMap(([id, k]) => { const b = books.get(k); return b ? [[id, b] as const] : [] })))
        if (!now) continue
        db.prepare('update own set json = ?, version = version + 1, updated_at = ? where user_id = ?').run(JSON.stringify(now), Date.now(), o.user_id)
        owns.push([o.user_id, o.version + 1, o.json])
      }
      if (owns.length) before[0].owns = owns
      undo = remember(['hidden'], before)
      log(req, 'Juntar repetidos', String(groups.length))
    })()
    return { done: groups.length, undo }
  })
  /** Two books that only share their name. */
  app.post('/admin/repeated/apart', admin, async req => {
    const { id } = z.object({ id: z.string().max(64) }).parse(req.body)
    if (!db.prepare('insert or ignore into apart(sort_title, sort_author) select sort_title, sort_author from books where id = ?').run(id).changes && !count('select count(*) from books where id = ?', id)) throw new HttpError(404, 'Ese libro no existe')
    return { ok: true }
  })

  // ---- What the series lack

  type Row = { id: string; title: string; authors: string; series: string }
  let kept: { at: number; gaps: Omit<Gap, 'book'>[]; ids: Map<string, string> } | undefined
  function gaps() {
    const at = count('select total_changes()')
    if (kept?.at === at) return kept
    const by = new Map<string, { names: Map<string, number>; authors: Map<string, number>; have: Map<number, string>; loose: number }>()
    for (const b of db.prepare('select id, title, authors, series from books where missing = 0 and series is not null').all() as Row[]) {
      const p = placeOf(b)
      if (!p.key) continue
      let s = by.get(p.key)
      if (!s) by.set(p.key, s = { names: new Map(), authors: new Map(), have: new Map(), loose: 0 })
      s.names.set(p.name, (s.names.get(p.name) ?? 0) + 1)
      for (const a of JSON.parse(b.authors) as string[]) s.authors.set(a, (s.authors.get(a) ?? 0) + 1)
      if (p.from === undefined) { s.loose++; continue }
      for (let v = Math.ceil(p.from); v <= Math.floor(p.to!); v++) if (!s.have.has(v)) s.have.set(v, b.id)
    }
    const most = (m: Map<string, number>) => [...m].sort((a, b) => b[1] - a[1]), found: Omit<Gap, 'book'>[] = [], ids = new Map<string, string>()
    for (const [key, s] of by) {
      const have = [...s.have.keys()].filter(v => v > 0).sort((a, b) => a - b), missing: number[] = []
      if (have.length < 2) continue
      for (let v = 1; v < have[have.length - 1]; v++) if (!s.have.has(v)) missing.push(v)
      // With books that do not say which they are, the gap may be one of them. With hardly any of a long one, it is not a gap.
      if (!missing.length || s.loose >= missing.length || missing.length > have.length + 2) continue
      const name = most(s.names)[0][0]
      found.push({ name, authors: most(s.authors).slice(0, 2).map(a => a[0]), have, missing })
      ids.set(name, s.have.get(have[0])!)
    }
    found.sort((a, b) => a.missing.length - b.missing.length || b.have.length - a.have.length || a.name.localeCompare(b.name, 'es'))
    return kept = { at, gaps: found, ids }
  }
  app.get('/series/gaps', pre, async req => {
    const q = first(req.query), page = pageOf(q.page), g = gaps(), words = fold(q.q ?? '').split(' ').filter(Boolean)
    const all = words.length ? g.gaps.filter(s => { const t = fold(`${s.name} ${s.authors.join(' ')}`); return words.every(w => t.includes(w)) }) : g.gaps
    const some = all.slice(page * PAGE, (page + 1) * PAGE), books = new Map(summariesByIds(db, req.user.id, some.map(s => g.ids.get(s.name)!)).map(b => [b.id, b]))
    return { page, total: all.length, items: some.map(s => ({ ...s, book: books.get(g.ids.get(s.name)!) })) }
  })
}
