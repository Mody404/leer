// What each person keeps of their own (lists, opinions, plans…) names books. When two copies of one are put together, what was said
// of the one put away goes on being said of the one that stays. The data is the apps': whatever has another shape is left as it is.

type Obj = Record<string, unknown>
const isObj = (x: unknown): x is Obj => typeof x === 'object' && x !== null && !Array.isArray(x)

/** The same, with the books in `to` in the place of those put away; null when none of them is named. */
export function swapped(data: unknown, to: Map<string, Obj>): Obj | null {
  if (!isObj(data)) return null
  let some = false
  const id = (x: unknown) => { const b = typeof x === 'string' ? to.get(x) : undefined; if (b) some = true; return b ? b.id as string : x }
  const once = (l: unknown[], key: (x: unknown) => unknown) => { const seen = new Set<unknown>(); return l.filter(x => { const k = key(x); if (k === undefined) return true; return seen.has(k) ? false : (seen.add(k), true) }) }
  const books = (l: unknown) => {
    if (!Array.isArray(l) || !l.some(b => isObj(b) && to.has(b.id as string))) return l
    return once(l.map(b => { const n = isObj(b) ? to.get(b.id as string) : undefined; if (n) some = true; return n ?? b }), b => (isObj(b) ? b.id : undefined))
  }
  // One that already says something of the book that stays keeps what it says.
  const byId = (o: unknown) => {
    if (!isObj(o) || !Object.keys(o).some(k => to.has(k))) return o
    const out: Obj = {}
    for (const [k, v] of Object.entries(o)) if (!to.has(k)) out[k] = v
    for (const [k, v] of Object.entries(o)) if (to.has(k)) { const n = id(k) as string; if (!Object.hasOwn(out, n)) out[n] = v }
    return out
  }
  const out: Obj = { ...data }
  if (Array.isArray(data.lists)) out.lists = data.lists.map(l => (isObj(l) ? { ...l, ...('books' in l ? { books: books(l.books) } : {}) } : l))
  if ('wished' in data) out.wished = books(data.wished)
  if (Array.isArray(data.hidden) && data.hidden.some(x => to.has(x as string))) out.hidden = once(data.hidden.map(id), x => x)
  for (const k of ['opinions', 'plans']) if (k in data) out[k] = byId(data[k])
  return some ? out : null
}
