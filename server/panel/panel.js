'use strict'
// The page for running the library: no framework and nothing from outside. Whatever people wrote is only ever put in as text.

// ---- Small tools

const $ = (s, from = document) => from.querySelector(s)
/** h('p.quiet', { onclick }, 'text', node, …) */
function h(what, props, ...inside) {
  const [tag, ...classes] = what.split('.'), e = document.createElement(tag)
  if (classes.length) e.className = classes.join(' ')
  if (props instanceof Node || typeof props !== 'object' || props === null || Array.isArray(props)) { inside.unshift(props); props = {} }
  for (const [k, v] of Object.entries(props)) {
    if (v === undefined || v === null || v === false) continue
    if (k.startsWith('on')) e.addEventListener(k.slice(2), v)
    else if (k in e && k !== 'list' && k !== 'form') e[k] = v
    else e.setAttribute(k, v === true ? '' : v)
  }
  e.append(...inside.flat(9).filter(x => x !== null && x !== undefined && x !== false))
  return e
}
/** Puts these in place of what there was; what is missing does not count. */
const fill = (e, ...inside) => e.replaceChildren(...inside.flat(9).filter(x => x !== null && x !== undefined && x !== false))
const PATHS = {
  home: 'M4 19V9l8-5 8 5v10zM10 19v-5h4v5', books: 'M5 4h4v16H5zM9 7h4v13H9zM14.500 7.500l3.600-1 3.400 12.500-3.600 1z', ask: 'M5 5h14v11h-7l-4 4v-4H5zM12 8v5M9.500 10.500h5', flag: 'M6 21V4h11l-2 4 2 4H6', star: 'M12 4l2.500 5.200 5.700.7-4.200 3.900 1.100 5.600L12 16.700 6.900 19.400 8 13.800 3.800 9.900l5.700-.7z',
  people: 'M9 11a3.500 3.500 0 100-7 3.500 3.500 0 000 7zM2.500 20c.4-3.600 3-5.500 6.500-5.500s6.100 1.900 6.500 5.500M16 4.500a3.500 3.500 0 010 6M18 15c2 .7 3.200 2.400 3.500 5', log: 'M8 6h12M8 12h12M8 18h12M4 6h.01M4 12h.01M4 18h.01', gear: 'M4 7h9M17 7h3M4 17h3M11 17h9M15 4.800v4.400M9 14.800v4.400',
  wand: 'M5 19L15 9M13 7l4 4M18 3v4M16 5h4M7 4v3M5.500 5.500h3M19 14v3M17.500 15.500h3', copies: 'M8 8h11v12H8zM5 16V4h11', steps: 'M4 5h5v5H4zM11 5h9M11 9h6M4 14h5v5H4zM11 14h9M11 18h6',
  up: 'M12 16V4M7 9l5-5 5 5M5 20h14', down: 'M12 4v12M7 11l5 5 5-5M5 20h14', x: 'M6 6l12 12M18 6L6 18', left: 'M14.500 5l-7 7 7 7', right: 'M9.500 5l7 7-7 7', check: 'M5 12.500l4.500 4.500L19 7', wait: 'M12 4a8 8 0 108 8', plus: 'M12 5v14M5 12h14', warn: 'M12 4L2.500 20h19zM12 10v4.500M12 17.300v.01', out: 'M10 5H5v14h5M14 8l4 4-4 4M18 12H9',
}
function icon(name) {
  const NS = 'http://www.w3.org/2000/svg', s = document.createElementNS(NS, 'svg'), p = document.createElementNS(NS, 'path')
  s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('class', 'i'); s.setAttribute('aria-hidden', 'true'); p.setAttribute('d', PATHS[name]); s.append(p)
  return s
}
const N = new Intl.NumberFormat('es-ES', { useGrouping: 'always' }), n = x => N.format(x ?? 0)
const some = (x, one, many) => `${n(x)} ${x === 1 ? one : many}`
const size = b => { if (!b) return ''; const u = ['KB', 'MB', 'GB', 'TB']; let i = -1; do { b /= 1024; i++ } while (b >= 1000 && i < 3); return `${new Intl.NumberFormat('es-ES', { maximumFractionDigits: b < 10 && i > 0 ? 1 : 0 }).format(Math.max(b, 1))} ${u[i]}` }
const spell = s => { const m = Math.round(s / 60); return s <= 0 ? '0 min' : m < 1 ? 'menos de 1 min' : m < 60 ? `${m} min` : `${n(Math.floor(m / 60))} h${m % 60 ? ` ${m % 60} min` : ''}` }
const day = (t, more = {}) => new Date(t).toLocaleDateString('es-ES', { day: 'numeric', month: 'short', year: 'numeric', ...more })
const moment = t => new Date(t).toLocaleString('es-ES', { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' })
const ago = t => { if (!t) return 'nunca'; const m = (Date.now() - t) / 60000; return m < 2 ? 'ahora mismo' : m < 60 ? `hace ${Math.round(m)} min` : m < 1440 ? `hace ${some(Math.round(m / 60), 'hora', 'horas')}` : m < 43200 ? `hace ${some(Math.round(m / 1440), 'día', 'días')}` : day(t) }
const later = (ms, f) => { let t; return (...a) => { clearTimeout(t); t = setTimeout(() => f(...a), ms) } }
const FORMATS = { epub: 'EPUB', pdf: 'PDF' }

// ---- Talking to the server

class Refused extends Error { constructor(status, message) { super(message); this.status = status } }
const HEAD = { 'x-leer-panel': '1' }
const NO_WAY = 'No se puede conectar con el servidor. Comprueba la conexión y prueba otra vez.'
async function call(method, path, body, base = '../api') {
  let r
  try { r = await fetch(base + path, { method, headers: { ...HEAD, ...(body === undefined ? {} : { 'content-type': 'application/json' }) }, body: body === undefined ? undefined : JSON.stringify(body) }) } catch { throw new Refused(0, NO_WAY) }
  const said = await r.json().catch(() => ({}))
  if (r.ok) return said
  if (r.status === 401 && base === '../api') enter('La sesión ha caducado. Vuelve a entrar.')
  throw new Refused(r.status, said.message || `El servidor ha contestado con un error (${r.status}).`)
}
const get = p => call('GET', p), post = (p, b) => call('POST', p, b), patch = (p, b) => call('PATCH', p, b), erase = p => call('DELETE', p)
const enc = encodeURIComponent
/** With how far it has got, which fetch does not tell. */
const send = (method, path, file, onStep) => new Promise((ok, no) => {
  const x = new XMLHttpRequest()
  x.open(method, `../api${path}`); x.responseType = 'json'
  x.setRequestHeader('x-leer-panel', '1'); x.setRequestHeader('content-type', 'application/octet-stream')
  x.upload.onprogress = e => onStep?.(e.lengthComputable ? e.loaded / e.total : 0)
  x.onload = () => { if (x.status < 300) return ok(x.response); if (x.status === 401) enter('La sesión ha caducado. Vuelve a entrar.'); no(new Refused(x.status, x.response?.message || (x.status === 413 ? 'El archivo es demasiado grande' : 'No se ha podido enviar'))) }
  x.onerror = () => no(new Refused(0, NO_WAY)); x.send(file)
})

// ---- What is said, and what is asked

function toast(text, action) {
  let box = $('.toasts')
  if (!box) { box = h('div.toasts', { role: 'status', popover: 'manual' }); document.body.append(box) }
  // Over the dialogs too, which are above everything else.
  try { box.hidePopover(); } catch { /* it was not showing */ }
  try { box.showPopover() } catch { /* an old browser: it stays in its place */ }
  while (box.children.length > 2) box.firstChild.remove()
  const t = h('div.toast', h('span', text), action && h('button', { type: 'button', onclick: () => { t.remove(); action.run() } }, action.name))
  box.append(t); setTimeout(() => t.remove(), action ? 9000 : 4000)
}
const trouble = e => { if (!(e instanceof Refused)) console.error(e); if (e.status !== 401) toast(e instanceof Refused ? e.message : 'Algo ha fallado. Recarga la página y prueba otra vez.') }
/** A button that shows it is at work, and does not do it twice. */
function button(text, run, { kind = '', icon: i, type = 'button', ...rest } = {}) {
  const e = h(`button.button${kind ? '.' + kind.split(' ').join('.') : ''}`, { type, ...rest }, i && icon(i), kind.includes('icon') ? null : h('span', text))
  if (kind.includes('icon')) { e.setAttribute('aria-label', text); e.title = text }
  if (run) e.addEventListener('click', async ev => {
    if (e.classList.contains('busy')) return
    e.classList.add('busy'); e.setAttribute('aria-busy', 'true')
    try { await run(ev) } catch (x) { trouble(x) } finally { e.classList.remove('busy'); e.removeAttribute('aria-busy') }
  })
  return e
}
/** A box with fields. Gives what was put in them, or null when it is left. `act` may refuse, and the box stays. */
function ask({ title, text, fields = [], action, danger, act }) {
  return new Promise(end => {
    let out = null
    const wrong = h('p.bad.small', { role: 'alert', hidden: true }), go = button(action, null, { kind: danger ? 'main danger' : 'main', type: 'submit' })
    const form = h('form', { onsubmit: async e => {
      e.preventDefault(); if (go.classList.contains('busy')) return
      const got = Object.fromEntries(fields.map(f => [f.name, f.input.type === 'checkbox' ? f.input.checked : f.input.value.trim()]))
      go.classList.add('busy'); wrong.hidden = true
      try { out = (act ? await act(got) : got) ?? got; box.close() } catch (x) { if (!(x instanceof Refused)) console.error(x); wrong.textContent = x.message; wrong.hidden = false } finally { go.classList.remove('busy') }
    } }, h('h2', title), text && h('p.quiet', text), fields.map(f => field(f.label, f.input)), wrong, h('div.ends', button('Cancelar', () => box.close(), { kind: 'plain' }), go))
    const box = h('dialog.box', form)
    box.addEventListener('close', () => { box.remove(); end(out) })
    document.body.append(box); box.showModal(); if (fields[0]) fields[0].input.focus()
  })
}
const field = (label, input) => h('label.field', h('span', label), input)
const choice = (options, value, props = {}) => { const s = h('select', props, options.map(([v, t]) => h('option', { value: v }, t))); s.value = value; return s }
const blank = (title, text, ...more) => h('div.empty', h('h2', title), text && h('p', text), more)
const waiting = () => { const i = icon('wait'); i.classList.add('spin'); return h('div.empty', { 'aria-label': 'Cargando' }, i) }

function cover(b, big) {
  let k = 0; for (const c of b.id) k = (k * 31 + c.codePointAt(0)) & 0xffffff
  const e = h(`div.cover.k${k % 9}${big ? '.big' : ''}`, big ? b.title : b.title.slice(0, 22))
  if (b.hasCover !== false) e.append(h('img', { src: `../api/books/${enc(b.id)}/cover?w=${big ? 480 : 240}&v=${b.coverV ?? 0}`, alt: '', loading: big ? 'eager' : 'lazy', onerror() { this.remove() } }))
  return e
}

// ---- Coming in

/** The logo: a book with ears, and a tail that marks the page. */
function logo() {
  const s = document.createElement('span'); s.className = 'mark'; s.setAttribute('aria-hidden', 'true')
  s.innerHTML = '<svg viewBox="0 0 232 364"><circle class="ear" cx="46" cy="42" r="42"/><circle class="ear" cx="144" cy="42" r="42"/><path class="book" d="M22 54H172Q190 54 190 72V282Q190 300 172 300H22Q0 300 0 278V76Q0 54 22 54Z"/><path class="pages" d="M190 252H28Q16 252 16 264T28 276H190Z"/><path class="tail" d="M112 262V318C112 356 160 352 172 326S212 314 226 336"/><circle class="eye" cx="66" cy="142" r="10"/><circle class="eye" cx="124" cy="142" r="10"/></svg>'
  return s
}

let me = null
function enter(why) {
  me = null; clearInterval(beat)
  for (const d of document.querySelectorAll('dialog')) d.remove()
  const user = h('input', { autocomplete: 'username', autocapitalize: 'none', spellcheck: false, required: true }), pass = h('input', { type: 'password', autocomplete: 'current-password', required: true })
  const wrong = h('p.bad', { role: 'alert' }, why ?? ''), go = button('Entrar', null, { kind: 'main', type: 'submit' })
  fill(document.body, h('div.enter', h('form', { onsubmit: async e => {
    e.preventDefault(); if (go.classList.contains('busy')) return
    go.classList.add('busy'); wrong.textContent = ''
    try { me = (await call('POST', '/session', { username: user.value.trim(), password: pass.value }, '.')).user; frame() } catch (x) { wrong.textContent = x.message; pass.select() } finally { go.classList.remove('busy') }
  } }, h('div', h('h1.logo', logo(), 'Ratona'), h('p.quiet', 'Administración de la biblioteca')), field('Usuario', user), field('Contraseña', pass), wrong, go)))
  user.focus()
}
const leave = async () => { await call('DELETE', '/session', undefined, '.'); enter() }

// ---- The frame, with a page inside

const PAGES = {
  resumen: ['Resumen', 'home', summary], libros: ['Libros', 'books', library], completar: ['Completar', 'wand', complete], repetidos: ['Repetidos', 'copies', repeated], series: ['Series', 'steps', series], peticiones: ['Peticiones', 'ask', requests], avisos: ['Avisos', 'flag', reports], resenas: ['Reseñas', 'star', reviews],
  usuarios: ['Usuarios', 'people', users], registro: ['Registro', 'log', history_], sistema: ['Sistema', 'gear', system],
}
let main, now = '', beat = 0, turn = 0
const counts = {}
function frame() {
  const side = h('nav.side', { 'aria-label': 'Secciones' }, h('div.brand', logo(), 'Ratona'), Object.entries(PAGES).map(([k, [name, i]]) => { counts[k] = h('span.count', { hidden: true }); return h('a', { href: `#/${k}`, 'data-page': k }, icon(i), name, counts[k]) }),
    h('div.me.stack', h('span.small.quiet.cut', me.username), button('Salir', leave, { icon: 'out' })))
  main = h('main', { tabIndex: -1 })
  fill(document.body, h('div.frame', side, main))
  clearInterval(beat); beat = setInterval(() => { if (!document.hidden) tally().catch(() => {}) }, 60_000)
  now = ''; go()
}
/** What waits for an answer, beside its section. */
function mark(o) { for (const [k, v] of [['peticiones', o.requests], ['avisos', o.reports]]) { counts[k].hidden = !v; counts[k].textContent = n(v) } }
async function tally() { const o = await get('/admin/overview'); mark(o); return o }
const where = () => { const [path, q] = location.hash.replace(/^#\/?/, '').split('?'); return { page: Object.hasOwn(PAGES, path) ? path : 'resumen', q: new URLSearchParams(q) } }
async function go() {
  if (!me) return
  const { page, q } = where()
  if (page === now && page === 'libros') { shelf?.follow(q); return }
  // Going back leaves behind what was open over the page, which asks if there is something to lose.
  if (now) $('dialog.drawer')?.dispatchEvent(new Event('cancel', { cancelable: true }))
  const mine = ++turn
  now = page
  for (const a of document.querySelectorAll('.side a')) if (a.dataset.page === page) { a.setAttribute('aria-current', 'page'); a.scrollIntoView({ block: 'nearest', inline: 'nearest' }) } else a.removeAttribute('aria-current')
  document.title = `${PAGES[page][0]}, Ratona`
  $('.floor')?.remove(); shelf = null
  const head = h('div.top', h('h1', PAGES[page][0])), body = h('div.stack', waiting())
  main.replaceChildren(head, body); scrollTo(0, 0)
  const still = () => mine === turn && me
  try { await PAGES[page][2]({ head, body, q, still, again: () => { now = ''; return go() } }) } catch (e) {
    if (!still() || e.status === 401) return
    if (!(e instanceof Refused)) console.error(e)
    fill(body, blank('No se ha podido cargar', e instanceof Refused ? e.message : 'Algo ha fallado.', button('Probar otra vez', () => { now = ''; go() })))
  }
}
addEventListener('hashchange', go)

// ---- Summary

const MATTERS = [['faults', 'Dañados', 'faults'], ['repeated', 'Repetidos', 'repeated'], ['missing', 'Ya no están en la carpeta', 'missing'], ['nocover', 'Sin portada', 'noCover'], ['noauthor', 'Sin autor', 'noAuthor'], ['nocategory', 'Sin categoría', 'noCategory'], ['noabout', 'Sin resumen', 'noAbout'], ['noyear', 'Sin año', 'noYear'], ['unread', 'Sin abrir por nadie', 'unread']]
const fact = (value, name, more) => h('div.card.fact', h('b', value), h('div', name), more && h('div.small.quiet', more))
const line = (href, name, value, i, bad) => h('a', { href }, i && icon(i), h(`span.grow${bad ? '.bad' : ''}`, name), value !== undefined && h('span.quiet.num', value), icon('right'))
function chart(days) {
  const by = new Map(days.map(d => [d.day, d])), today = new Date(), all = []
  for (let i = 29; i >= 0; i--) { const d = new Date(today.getFullYear(), today.getMonth(), today.getDate() - i), k = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; all.push({ at: d, seconds: 0, readers: 0, ...by.get(k) }) }
  const top = Math.max(1, ...all.map(d => d.seconds)), total = all.reduce((s, d) => s + d.seconds, 0), told = h('span.small.quiet', `${spell(total)} en total`)
  const say = d => `${day(d.at, { year: undefined })}: ${d.seconds ? `${spell(d.seconds)}, ${some(d.readers, 'persona', 'personas')}` : 'nada'}`
  return h('div.card', h('div.row.wrap', h('h2.grow', 'Lectura de los últimos 30 días'), told),
    h('div.bars', { role: 'img', 'aria-label': `Tiempo leído cada día. ${spell(total)} en total.`, onmouseleave: () => told.textContent = `${spell(total)} en total` }, all.map(d => {
      const bar = h(`i${d.seconds ? '' : '.none'}`, { title: say(d), onmouseenter: () => told.textContent = say(d) }); bar.style.setProperty('--h', `${d.seconds / top * 100}%`); return bar
    })), h('div.row.small.quiet', h('span.grow', day(all[0].at, { year: undefined })), 'Hoy'))
}
async function summary({ head, body, still }) {
  const o = await tally(); if (!still()) return
  head.append(button('Subir libros', () => upload(), { icon: 'up', kind: 'main' }))
  const age = o.lastBackup ? Math.floor((Date.now() - new Date(`${o.lastBackup}T12:00:00`)) / 86_400_000) : Infinity
  const wait = [o.requests && line('#/peticiones', 'Peticiones de libros', n(o.requests), 'ask'), o.reports && line('#/avisos', 'Avisos de libros', n(o.reports), 'flag'), o.hidden && line('#/libros?filter=hidden', 'Libros por publicar o retirados', n(o.hidden), 'books'),
    age > 7 && line('#/sistema', o.lastBackup ? `La última copia de seguridad es de hace ${some(age, 'día', 'días')}` : 'No hay ninguna copia de seguridad', undefined, 'warn', true), o.freeBytes < 5 * 1024 ** 3 && line('#/sistema', `Queda poco espacio: ${size(o.freeBytes)}`, undefined, 'warn', true)].filter(Boolean)
  const better = MATTERS.filter(([, , k]) => o[k] > 0)
  fill(body, 
    h('div.cards', fact(n(o.books), 'libros', `${n(o.epub)} EPUB, ${n(o.pdf)} PDF`), fact(n(o.users), o.users === 1 ? 'usuario' : 'usuarios', `${n(o.activeUsers)} esta semana`), fact(spell(o.secondsWeek), 'de lectura esta semana', 'entre todos'), fact(size(o.bytes) || '0', 'ocupan los libros', `quedan ${size(o.freeBytes)} libres`)),
    wait.length ? h('section.stack', h('h2', 'Por atender'), h('div.list', wait)) : null, chart(o.days),
    h('div.two', h('section.stack', h('h2', 'Se puede mejorar'), better.length ? h('div.list', better.map(([f, name, k]) => line(f === 'repeated' ? '#/repetidos' : `#/libros?filter=${f}`, name, n(o[k])))) : h('div.card.quiet', 'Todo en orden.')),
      h('section.stack', h('h2', 'Lo más leído este mes'), o.popular.length ? h('div.list', o.popular.map(p => h('a', { href: `#/libros?libro=${enc(p.book.id)}` }, cover(p.book), h('div.grow', h('div.cut', p.book.title), h('div.small.quiet.cut', p.book.authors.join(', '))), h('span.small.quiet', some(p.readers, 'persona', 'personas'))))) : h('div.card.quiet', 'Nadie ha leído este mes.'))))
}

// ---- What the books lack

const PARTS = { cover: 'Portada', description: 'Resumen', year: 'Año' }
const undoing = (undo, again) => ({ name: 'Deshacer', run: async () => { try { await post(`/admin/books/batch/${undo}/undo`); toast('Deshecho'); await again() } catch (e) { trouble(e) } } })
const lasts = books => { const m = Math.round(books * 3.6 / 60); return m < 2 ? 'un par de minutos' : m < 90 ? `unos ${m} minutos` : `unas ${n(Math.round(m / 60))} horas` }
async function complete({ body, still, again }) {
  let s = await get('/admin/finds'), items = s.items; if (!still()) return
  const top = h('div.card.stack'), all = h('div.row.wrap'), list = h('div.stack'), end = h('div.empty')
  fill(body, top, all, list, end)
  function status() {
    const fresh = s.waiting > items.length && !items.length
    fill(top, h('p', 'Busca en Apple Books y Open Library las portadas, los resúmenes y los años que faltan. Solo se les envían el título y el autor. Nada cambia en tus libros hasta que lo apruebes; mientras tanto, la app ya enseña el resumen encontrado. El que un epub lleva dentro se usa solo, sin buscar.'),
      s.running ? [h('progress', { max: s.total || 1, value: s.done, 'aria-label': 'Progreso' }), h('p.quiet.small.num', { role: 'status' }, `${n(s.done)} de ${n(s.total)}, con algo para ${n(s.found)}. Quedan ${lasts(s.total - s.done)}. Puedes cerrar esta página.`)]
        : s.problem ? h('p.bad', { role: 'alert' }, s.problem) : s.toAsk ? h('p.quiet.small', `${some(s.toAsk, 'libro', 'libros')} por mirar: tardaría ${lasts(s.toAsk)}.`) : h('p.quiet.small', 'Ya se han mirado todos los libros a los que les falta algo.'),
      (s.running || s.toAsk || fresh) && h('div.row.wrap', s.running ? button('Parar', async () => { s = { ...s, ...await post('/admin/finds/stop') }; setTimeout(tick, 1200) }) : s.toAsk ? button('Buscar lo que falta', async () => { s = { ...s, ...await post('/admin/finds/look') }; status(); setTimeout(tick, 1500) }, { kind: 'main', icon: 'wand' }) : null,
        fresh && button(`Ver ${some(s.waiting, 'propuesta', 'propuestas')}`, again)))
  }
  function proposals() {
    const seen = items.filter(i => i.parts.size)
    fill(all, items.length ? [h('h2.grow', some(s.waiting, 'libro con propuestas', 'libros con propuestas')), button(seen.length === 1 ? 'Aprobar este' : `Aprobar los ${n(Math.min(200, seen.length))}${seen.length > 200 ? ' primeros' : ' que se ven'}`, () => approve(seen), { kind: 'main', icon: 'check' })] : null)
    fill(end, s.waiting > items.length && items.length ? button('Ver más', more) : !items.length && !s.running && !s.waiting ? blank('No hay propuestas', s.toAsk ? 'Pulsa «Buscar lo que falta» y aparecerán aquí.' : 'Lo que se encuentre aparecerá aquí.') : null)
  }
  async function approve(which) {
    which = which.slice(0, 200)
    const r = await post('/admin/finds/apply', { books: which.map(i => ({ id: i.book.id, parts: [...i.parts] })) }); drop(which)
    toast(r.done === 1 ? '1 libro completado' : `${n(r.done)} libros completados`, r.undo && undoing(r.undo, again)); if (!items.length && s.waiting > 0) await again()
  }
  function drop(which) { for (const i of which) { i.row.remove(); items.splice(items.indexOf(i), 1); s.waiting = Math.max(0, s.waiting - 1) } proposals() }
  function draw(i) {
    i.parts = new Set(Object.keys(PARTS).filter(k => i[k]))
    const check = k => h('label.row.pick', h('input', { type: 'checkbox', checked: true, 'aria-label': `${PARTS[k]} de ${i.book.title}`, onchange: e => { if (e.target.checked) i.parts.add(k); else i.parts.delete(k); proposals() } }), h('span', k === 'year' ? `Año: ${i.year}` : PARTS[k]))
    const pic = i.cover ? h('div.cover.big.found', h('img', { src: `../api/admin/finds/${enc(i.book.id)}/cover`, alt: `Portada propuesta para ${i.book.title}`, loading: 'lazy' })) : cover(i.book, true), text = i.description && h('p.small.clamp', i.description)
    i.row = h('article.card.find', pic, h('div.stack.grow', h('div', h('h3', i.book.title), h('p.small.quiet', `${i.book.authors.join(', ') || 'Sin autor'}. De ${i.source}.`)), h('div.row.wrap', Object.keys(PARTS).filter(k => i[k]).map(check)),
      text && h('div', text, i.description.length > 260 && button('Leer entero', e => { text.classList.toggle('clamp'); $('span', e.currentTarget).textContent = text.classList.contains('clamp') ? 'Leer entero' : 'Leer menos' }, { kind: 'plain small' })),
      h('div.row.wrap', button('Aprobar', () => { if (!i.parts.size) return toast('Marca algo para poner'); return approve([i]) }), button('No es este', async () => { await post('/admin/finds/dismiss', { ids: [i.book.id] }); drop([i]) }, { kind: 'plain' }))))
    list.append(i.row)
  }
  async function more() { const have = new Set(items.map(i => i.book.id)), at = Math.floor(items.length / 20), next = await Promise.all([at, at + 1].map(p => get(`/admin/finds?page=${p}`))), fresh = next.flatMap(r => r.items).filter(i => !have.has(i.book.id) && have.add(i.book.id)); fresh.forEach(draw); items.push(...fresh); if (!fresh.length) return again(); proposals() }
  async function tick() {
    if (!still()) return
    try { const x = await get('/admin/finds'); if (!still()) return; const ended = s.running && !x.running; s = { ...x, items: undefined }; if (ended && !items.length && s.waiting) return again(); status(); if (!items.length) proposals() } catch (e) { if (e.status === 401) return }
    if (s.running) setTimeout(tick, 4000)
  }
  items.forEach(draw); status(); proposals(); if (s.running) setTimeout(tick, 3000)
}

// ---- The same book more than once

async function repeated({ body, still, again }) {
  const r = await get('/admin/repeated'); if (!still()) return
  if (!r.total) return fill(body, blank('No hay repetidos', 'Ningún libro está dos veces con el mismo título y autor.'))
  const groups = [], list = h('div.stack'), all = h('div.row.wrap'), end = h('div.empty')
  let total = r.total
  fill(body, h('p.quiet', 'Elige la copia que se queda. Las demás se retiran, sin borrar ningún archivo, y lo de quien las leía pasa a la que se queda: por dónde iba, subrayados, listas, opinión y plan. Si los archivos son muy distintos, un subrayado puede salir en su lista y no sobre la página.'), all, list, end)
  const tell = () => { fill(all, h('h2.grow', some(total, 'libro repetido', 'libros repetidos')), groups.length > 1 && button(`Juntar los ${n(Math.min(200, groups.length))} que se ven`, async () => {
    const m = await ask({ title: `¿Juntar ${n(Math.min(200, groups.length))} libros?`, text: 'De cada uno se queda la copia marcada. Después podrás deshacerlo.', action: 'Juntar', act: () => merge([...groups]) }); return m
  }, { kind: 'main', icon: 'check' })); fill(end, total > groups.length ? button('Ver más', async () => { const have = new Set(groups.map(g => g.best)), at = Math.floor(groups.length / 20), next = await Promise.all([at, at + 1].map(p => get(`/admin/repeated?page=${p}`))), fresh = next.flatMap(r => r.groups).filter(g => !have.has(g.best) && have.add(g.best)); if (!fresh.length) return again(); fresh.forEach(draw); tell() }) : null) }
  const drop = which => { for (const g of which) { g.row.remove(); groups.splice(groups.indexOf(g), 1); total-- } if (!total) return again(); if (!groups.length) return again(); tell() }
  async function merge(which) {
    which = which.slice(0, 200)
    const m = await post('/admin/repeated/merge', { groups: which.map(g => ({ keep: g.keep, drop: g.books.map(b => b.id).filter(id => id !== g.keep) })) })
    drop(which); toast(m.done === 1 ? 'Copias juntadas' : `${n(m.done)} libros juntados`, undoing(m.undo, again)); return true
  }
  function draw(g) {
    g.keep = g.best; groups.push(g)
    const copies = g.books.map((b, i) => {
      const facts = [`${FORMATS[b.format]}, ${size(b.sizeBytes)}`, b.series, b.year, b.language && `Idioma: ${b.language}`, b.category, b.readers ? some(b.readers, 'lector', 'lectores') : 'Sin lectores', b.marks && some(b.marks, 'marcador o subrayado', 'marcadores y subrayados'), !b.description && 'Sin resumen'].filter(Boolean)
      return h('label.copy', h('input', { type: 'radio', name: `g${g.best}`, checked: b.id === g.best, 'aria-label': `Quedarse con la copia ${i + 1} de ${b.title}`, onchange: () => { g.keep = b.id } }), cover(b, true), h('span.stack', h('b', b.title), b.fault && h('span.tag.bad', 'Dañado'), facts.map(f => h('span.small.quiet', f)), h('span.small.quiet.path', b.path), b.id === g.best && h('span.tag', 'Recomendada')))
    })
    g.row = h('article.card.stack', h('div', h('h3', g.books[0].title), h('p.small.quiet', g.books[0].authors.join(', ') || 'Sin autor')), h('div.copies', copies), h('div.row.wrap', button('Juntar', () => merge([g])), button('No son el mismo', async () => { await post('/admin/repeated/apart', { id: g.best }); drop([g]); toast('Apuntado: no volverán a salir') }, { kind: 'plain' })))
    list.append(g.row)
  }
  r.groups.forEach(draw); tell()
}

// ---- What the series lack

/** 1, 2, 3 and 5: "1 a 3 y 5". */
function spans(v) {
  const out = []; for (const x of v) { const l = out[out.length - 1]; if (l && l[1] === x - 1) l[1] = x; else out.push([x, x]) }
  // Two in a row are said one by one.
  for (let i = out.length - 1; i >= 0; i--) if (out[i][1] === out[i][0] + 1) out.splice(i, 1, [out[i][0], out[i][0]], [out[i][1], out[i][1]])
  const t = out.map(([a, b]) => a === b ? `${a}` : `${a} a ${b}`); return t.length > 1 ? `${t.slice(0, -1).join(', ')} y ${t[t.length - 1]}` : t[0] ?? ''
}
async function series({ head, body, still }) {
  const find = h('input', { type: 'search', placeholder: 'Serie o autor', 'aria-label': 'Buscar series' }), told = h('p.quiet.small', { role: 'status' }), list = h('div.list'), end = h('div.empty')
  find.style.maxWidth = '300px'
  let page = 0, shown = 0, asking = 0
  head.append(find)
  async function load(next) {
    const mine = ++asking, r = await get(`/series/gaps?page=${next}&q=${enc(find.value.trim())}`); if (!still() || mine !== asking) return
    page = next; if (!page) { list.replaceChildren(); shown = 0 } shown += r.items.length
    told.textContent = r.total ? `${some(r.total, 'serie a la que le faltan tomos', 'series a las que les faltan tomos')} entre los que hay.` : ''
    list.append(...r.items.map(g => h('div.wrap', g.book && cover(g.book), h('div.grow', h('b', g.name), h('div.small.quiet', g.authors.join(', ')), h('div.small', h('span', `${g.missing.length === 1 ? 'Falta el' : 'Faltan'} ${spans(g.missing)}. `), h('span.quiet', `Hay ${spans(g.have)}.`))), h('a.button', { href: `#/libros?q=${enc(g.name)}` }, 'Ver los que hay'))))
    list.hidden = !r.total; fill(end, !r.total ? blank(find.value ? 'Ninguna serie con ese nombre' : 'Ninguna serie incompleta') : shown < r.total ? button('Ver más', () => load(page + 1)) : null)
  }
  find.addEventListener('input', later(250, () => load(0).catch(trouble)))
  await load(0); if (still()) fill(body, h('p.quiet', 'Según el número que lleva cada libro. Quien lee puede pedir los que faltan desde la app, en «Pedir un libro».'), told, list, end)
}

// ---- Books

const FILTERS = [['all', 'Todos'], ['sent', 'Subidos aquí'], ['hidden', 'Por publicar o retirados'], ['edited', 'Editados'], ...MATTERS.map(([f, name]) => [f, name])]
const SORTS = [['title', 'Por título'], ['added', 'Los últimos llegados'], ['readers', 'Los más leídos'], ['size', 'Los más grandes']]
const STATES = { hidden: ['Oculto', ''], missing: ['No está', 'bad'] }
const MOST = 500
let shelf = null, categories = null
const names = async () => (categories ??= (await get('/categories')).map(c => c.name))
const datalist = async id => { const all = await names().catch(() => []); return h('datalist', { id }, all.map(c => h('option', { value: c }))) }

async function library({ head, body, q, still }) {
  let items = [], total = 0, page = 0, turnOf = 0, busy = false, last = -1
  const chosen = new Set()
  const find = h('input', { type: 'search', placeholder: 'Título, autor o serie', 'aria-label': 'Buscar libros' }), filter = choice(FILTERS, 'all', { 'aria-label': 'Mostrar' }), sort = choice(SORTS, 'title', { 'aria-label': 'Ordenar' }), category = choice([['', 'Todas las categorías']], '', { 'aria-label': 'Categoría' })
  const rows = h('tbody'), all = h('input', { type: 'checkbox', 'aria-label': 'Elegir los que se ven' }), told = h('p.quiet.small', { role: 'status' }), end = h('div')
  const table = h('table.books', h('thead', h('tr', h('th.c-box', all), h('th', 'Libro'), h('th.c-cat', 'Categoría'), h('th.c-size', 'Archivo'), h('th.c-read', 'Lectores'), h('th.c-state', h('span', { 'aria-label': 'Estado' })))), rows)
  head.append(button('Subir libros', () => upload(), { icon: 'up', kind: 'main' }))
  fill(body, h('div.filters', find, filter, category, sort), told, table, end)

  const row = b => {
    const box = h('input', { type: 'checkbox', checked: chosen.has(b.id), 'aria-label': `Elegir ${b.title}` }), [state, bad] = STATES[b.state] ?? []
    const tr = h('tr', { 'data-id': b.id, className: chosen.has(b.id) ? 'on' : '', onclick: e => { if (e.target.closest('.c-box')) return; edit(b.id) } },
      h('td.c-box', { onclick: e => { if (e.target !== box) box.click() } }, box), h('td', h('div.book', cover(b), h('div.grow', h('button.cut', { type: 'button' }, h('b', b.title)), h('div.small.quiet.cut', [b.authors.join(', ') || 'Sin autor', b.series].filter(Boolean).join(', '))))),
      h('td.c-cat.cut', b.category), h('td.c-size.quiet.small.num', `${FORMATS[b.format]}, ${size(b.sizeBytes)}`), h('td.c-read.quiet.num', b.readers ? n(b.readers) : ''),
      h('td.c-state', b.fault ? h('span.tag.bad', { title: b.fault }, 'Dañado') : state ? h(`span.tag${bad ? '.bad' : ''}`, state) : b.reports ? h('span.tag', some(b.reports, 'aviso', 'avisos')) : b.edited ? h('span.tag', 'Editado') : null))
    box.addEventListener('click', e => {
      const at = items.findIndex(x => x.id === b.id), from = e.shiftKey && last >= 0 ? Math.min(last, at) : at, to = e.shiftKey && last >= 0 ? Math.max(last, at) : at
      for (let i = from; i <= to; i++) { if (box.checked) { if (chosen.size < MOST) chosen.add(items[i].id) } else chosen.delete(items[i].id) }
      last = at; marks()
    })
    return tr
  }
  function marks() {
    for (const tr of rows.children) { const on = chosen.has(tr.dataset.id); tr.classList.toggle('on', on); $('input', tr).checked = on }
    all.checked = items.length > 0 && items.every(b => chosen.has(b.id)); all.indeterminate = !all.checked && chosen.size > 0
    $('.floor')?.remove()
    if (chosen.size) document.body.append(h('div.floor', { role: 'region', 'aria-label': 'Libros elegidos' }, h('span.num', some(chosen.size, 'elegido', 'elegidos')), chosen.size < Math.min(total, MOST) && button(total > MOST ? `Elegir los primeros ${MOST}` : `Elegir los ${n(total)}`, gather, { kind: 'plain' }),
      button('Cambiar', () => several([...chosen], () => { chosen.clear(); marks() }), { kind: 'main' }), button('No elegir ninguno', () => { chosen.clear(); marks() }, { kind: 'icon plain', icon: 'x' })))
  }
  all.addEventListener('change', () => { for (const b of items) if (all.checked) { if (chosen.size < MOST) chosen.add(b.id) } else chosen.delete(b.id); marks() })
  async function gather() { while (items.length < Math.min(total, MOST) && shelf === self) { const had = items.length; if (!busy) await more(); else await new Promise(r => setTimeout(r, 80)); if (!busy && items.length === had) break } for (const b of items.slice(0, MOST)) if (chosen.size < MOST) chosen.add(b.id); marks() }

  const asked = () => new URLSearchParams([['filter', filter.value], ['q', find.value.trim()], ['category', category.value], ['sort', sort.value]].filter(([k, v]) => v && !(k === 'filter' && v === 'all') && !(k === 'sort' && v === 'title')))
  /** `keep`: the same list again after a change, without losing the place nor what was chosen. */
  async function load(keep) {
    const mine = ++turnOf, upTo = keep ? page : 0; busy = true
    if (!keep) { rows.style.opacity = .5; chosen.clear(); last = -1; marks() }
    try {
      const got = [], q = asked(); let p = 0, sum = 0
      do { const r = await get(`/admin/books?${q}&page=${p}`); if (mine !== turnOf || !still()) return; got.push(...r.items); sum = r.total; if (!r.items.length) break } while (++p <= upTo)
      items = [...new Map(got.map(b => [b.id, b])).values()]; total = sum; page = Math.max(0, p - 1); show()
    } catch (e) { if (mine !== turnOf || !still()) return; table.hidden = true; told.textContent = ''; fill(end, blank('No se ha podido cargar', e.message, button('Probar otra vez', () => load()))) } finally { if (mine === turnOf) { busy = false; rows.style.opacity = '' } }
  }
  function show() {
    rows.replaceChildren(...items.map(row)); table.hidden = !items.length
    told.textContent = total ? some(total, 'libro', 'libros') : ''
    tail(); marks()
  }
  function tail() { fill(end, ...(!items.length ? [blank('No hay ninguno', asked().size ? 'Ningún libro cumple lo que has pedido.' : 'La biblioteca está vacía.', asked().size ? button('Quitar los filtros', () => { location.hash = '#/libros' }) : null)] : items.length < total ? [h('div.empty', button('Cargar más', more))] : [])) }
  async function more() {
    if (busy || items.length >= total) return
    busy = true; const mine = turnOf
    try { const r = await get(`/admin/books?${asked()}&page=${page + 1}`); if (mine !== turnOf || !still()) return; page++; const had = new Set(items.map(b => b.id)), fresh = r.items.filter(b => !had.has(b.id)); items.push(...fresh); total = r.items.length ? r.total : items.length; rows.append(...fresh.map(row)); tail(); marks() } catch (e) { if (still()) trouble(e) } finally { if (mine === turnOf) busy = false }
  }
  const watch = new IntersectionObserver(e => { if (!still()) return watch.disconnect(); if (e[0].isIntersecting && items.length) more() }, { rootMargin: '600px' }); watch.observe(end)

  /** The address keeps what is being looked at: going back and reloading work. */
  let applied = null
  const write = () => { const q = asked().toString(); if (!still() || q === applied) return; applied = q; location.hash = `#/libros${q ? `?${q}` : ''}`; load() }
  const self = shelf = {
    follow(q) {
      const id = q.get('libro'); q = new URLSearchParams(q); q.delete('libro')
      // What is written here has already been asked for: this is another address, or going back.
      if (q.toString() !== applied) {
        applied = q.toString(); find.value = q.get('q') ?? ''
        filter.value = FILTERS.some(([f]) => f === q.get('filter')) ? q.get('filter') : 'all'; sort.value = SORTS.some(([s]) => s === q.get('sort')) ? q.get('sort') : 'title'
        const c = q.get('category') ?? ''; if (c && ![...category.options].some(o => o.value === c)) category.append(h('option', { value: c }, c)); category.value = c
        load()
      }
      if (id) { history.replaceState(null, '', `#/libros${applied ? `?${applied}` : ''}`); edit(id) }
    },
    reload: () => load(true), beside: (id, step) => items[items.findIndex(b => b.id === id) + step]?.id, place: id => { const i = items.findIndex(b => b.id === id); return i < 0 ? null : [i + 1, total] },
    async ahead(id) { if (items.at(-1)?.id === id) await more() },
    renew(b) { const i = items.findIndex(x => x.id === b.id); if (i < 0) return; items[i] = b; rows.children[i]?.replaceWith(row(b)) },
  }
  find.addEventListener('input', later(300, write)); for (const s of [filter, sort, category]) s.addEventListener('change', write)
  shelf.follow(q)
  const list = await names().catch(() => []); if (still()) { const c = category.value; category.replaceChildren(h('option', { value: '' }, 'Todas las categorías'), ...[...new Set(c ? [...list, c] : list)].map(x => h('option', { value: x }, x))); category.value = c }
}

const people = t => t.split('\n').map(x => x.trim()).filter(Boolean)
/** `gone` is told when a book is deleted for good. */
async function edit(id, gone) {
  if ($('dialog.drawer')) return
  let b, sure = false, form = {}, changed = false
  const box = h('dialog.drawer', { 'aria-label': 'Editar el libro' }), bar = h('div.bar'), inside = h('div.in', waiting()), foot = h('div.foot')
  const values = () => ({ title: form.title.value.trim(), authors: people(form.authors.value), series: form.series.value.trim(), category: form.category.value.trim(), language: form.language.value.trim(), year: form.year.value.trim(), description: form.description.value.trim() })
  /** Only what was changed is sent. */
  const diff = () => { if (!b || !form.title) return {}; const v = values(), out = {}; for (const k of Object.keys(v)) if (JSON.stringify(v[k]) !== JSON.stringify(k === 'authors' ? b.authors : (b[k] ?? '').trim())) out[k] = v[k]; if (!out.title) delete out.title; if (!out.category) delete out.category; return out }
  const dirty = () => Object.keys(diff()).length > 0
  const mayLeave = async () => !dirty() || sure || !!(await ask({ title: '¿Salir sin guardar?', text: 'Has cambiado cosas de este libro.', action: 'No guardar', danger: true }))
  const close = async () => { if (await mayLeave()) { sure = true; box.close() } }
  async function open(next) { fill(inside, waiting()); foot.replaceChildren(); form = {}; try { b = await get(`/admin/books/${enc(next)}`); draw() } catch (e) { fill(inside, blank('No se ha podido abrir', e.message)); b = null; heading() } }
  async function step(d) { const next = shelf?.beside(b.id, d); if (next && await mayLeave()) { await open(next); shelf?.ahead(next).then(() => heading()).catch(() => {}) } }
  function took(x, said) { b = x; changed = true; shelf?.renew(x); draw(); toast(said) }
  async function save(then) {
    const d = diff()
    if (Object.keys(d).length) { b = await patch(`/admin/books/${enc(b.id)}`, d); changed = true; categories = d.category ? null : categories; shelf?.renew(b); toast('Guardado') }
    if (then) { const next = shelf?.beside(b.id, 1); if (next) { await open(next); shelf?.ahead(next).then(() => heading()).catch(() => {}) } else box.close() } else draw()
  }
  function heading() {
    const at = b && shelf?.place(b.id), p = button('Libro anterior', () => step(-1), { kind: 'icon plain', icon: 'left' }), f = button('Libro siguiente', () => step(1), { kind: 'icon plain', icon: 'right' })
    p.disabled = !b || !shelf?.beside(b.id, -1); f.disabled = !b || !shelf?.beside(b.id, 1)
    bar.replaceChildren(button('Cerrar', close, { kind: 'icon plain', icon: 'x' }), h('span.grow.quiet.small.num', at ? `${n(at[0])} de ${n(at[1])}` : ''), p, f)
  }
  function draw() {
    heading()
    const text = (name, props = {}) => form[name] = h('input', { value: b[name] ?? '', oninput: ends, ...props })
    form = {}
    form.authors = h('textarea', { value: b.authors.join('\n'), rows: 2, oninput: ends }); form.description = h('textarea', { value: b.description ?? '', rows: 7, maxLength: 20000, oninput: ends })
    const pick = (accept, run) => { const i = h('input', { type: 'file', accept, hidden: true, onchange: () => { if (i.files[0]) run(i.files[0]); i.value = '' } }); return i }
    const setCover = async f => { try { took(await send('PUT', `/admin/books/${enc(b.id)}/cover`, f), 'Portada cambiada') } catch (e) { trouble(e) } }
    const image = pick('image/*', f => guarded(() => setCover(f))), fileStep = h('span.small.quiet'), file = pick('.epub,.pdf', f => guarded(async () => {
      if (!await ask({ title: '¿Cambiar el archivo?', text: `«${f.name}» ocupará el lugar del actual. Cada persona conserva su sitio y sus subrayados.`, action: 'Cambiar' })) return
      try { took(await send('PUT', `/admin/books/${enc(b.id)}/file`, f, s => fileStep.textContent = s < 1 ? `Enviando, ${Math.round(s * 100)} %` : 'Comprobando el archivo'), 'Archivo cambiado') } catch (e) { fileStep.textContent = ''; trouble(e) }
    }))
    /** These draw the page again: what was being written would be lost. */
    async function guarded(run) { if (dirty()) { toast('Guarda antes los cambios'); return } await run() }
    const art = h('div', cover(b, true)); drops(art, fs => { const f = fs.find(x => x.type.startsWith('image/')); if (f) guarded(() => setCover(f)) })
    const shown = h('input', { type: 'checkbox', role: 'switch', checked: b.state === 'visible', disabled: b.state === 'missing', onchange: async () => { if (dirty()) { shown.checked = !shown.checked; toast('Guarda antes los cambios'); return } shown.disabled = true; try { took(await patch(`/admin/books/${enc(b.id)}`, { hidden: !shown.checked }), shown.checked ? 'Publicado' : 'Retirado de la biblioteca') } catch (e) { shown.checked = !shown.checked; shown.disabled = false; trouble(e) } } })
    fill(inside, 
      h('div.row.wrap', art, h('div.grow.stack', h('div', h('h2', b.title), h('p.quiet.small', `${FORMATS[b.format]}, ${size(b.sizeBytes)}. Llegó el ${day(b.addedAt)}.`), h('p.quiet.small', b.readers ? `${some(b.readers, 'persona lo ha abierto', 'personas lo han abierto')}.` : 'Nadie lo ha abierto todavía.')), h('div.row.wrap', button('Cambiar la portada', () => image.click()), image))),
      b.fault && h('div.card.bad', b.fault), b.reports ? h('a.button', { href: '#/avisos', onclick: () => { sure = true; box.close() } }, some(b.reports, 'aviso sin contestar', 'avisos sin contestar')) : null,
      h('div.group', field('Título', text('title', { maxLength: 400, required: true })), field('Autores, uno en cada línea', form.authors), h('div.pair', field('Serie, con el número al final', text('series', { maxLength: 200, placeholder: 'Bahía 2' })), field('Categoría', text('category', { maxLength: 100, list: 'cats' })), field('Idioma', text('language', { maxLength: 20, placeholder: 'es' })), field('Año', text('year', { maxLength: 10, inputMode: 'numeric' }))), field('Resumen', form.description)),
      h('div.group', h('label.switch', h('span', b.state === 'missing' ? 'Su archivo ya no está en la carpeta' : 'Se ve en la biblioteca'), shown)),
      h('div.group', h('h3', 'Archivo'), h('p.quiet.small.cut', { title: b.path }, b.path), h('div.row.wrap', h('a.button', { href: `../api/books/${enc(b.id)}/file`, download: `${b.title}.${b.format}` }, icon('down'), 'Descargar'), button('Cambiar el archivo', () => file.click()), file, fileStep)),
      h('div.row.wrap', b.edited || b.newFile ? button('Dejar como estaba', async () => { if (await ask({ title: '¿Dejar el libro como estaba?', text: 'Se pierden todos los cambios hechos en sus datos, su portada y su archivo.', action: 'Dejar como estaba', danger: true })) took(await post(`/admin/books/${enc(b.id)}/restore`), 'Como estaba') }) : null,
        b.sent ? button('Borrar del todo', async () => { if (await ask({ title: `¿Borrar «${b.title}»?`, text: 'Se borra también su archivo, y no se puede deshacer.', action: 'Borrar', danger: true, act: () => erase(`/admin/books/${enc(b.id)}`) })) { sure = true; changed = true; toast('Borrado'); gone?.(b.id); box.close() } }, { kind: 'danger' }) : null))
    datalist('cats').then(d => { if (!$('datalist', inside)) { inside.append(d); form.category?.setAttribute('list', 'cats') } })
    ends()
  }
  function ends() {
    const on = dirty(), next = shelf?.beside(b.id, 1), s = button('Guardar', () => save()), t = button(on ? 'Guardar y seguir' : 'Siguiente', () => save(true), { kind: 'main' })
    s.disabled = !on || !form.title.value.trim(); t.disabled = !form.title.value.trim(); foot.replaceChildren(s, ...(next ? [t] : [])); if (!next) s.classList.add('main')
  }
  box.append(bar, inside, foot)
  box.addEventListener('cancel', e => { e.preventDefault(); close() })
  box.addEventListener('keydown', e => { if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 's') { e.preventDefault(); const s = foot.firstChild; if (s && !s.disabled) s.click() } })
  box.addEventListener('close', () => { box.remove(); if (changed) shelf?.reload() })
  document.body.append(box); box.showModal(); heading(); await open(id)
}

async function several(ids, done) {
  const f = { category: h('input', { list: 'cats2', maxLength: 100, placeholder: 'Sin cambios' }), series: h('input', { maxLength: 200, placeholder: 'Sin cambios' }), authors: h('textarea', { rows: 2, placeholder: 'Sin cambios' }), language: h('input', { maxLength: 20, placeholder: 'Sin cambios' }), hidden: choice([['', 'Sin cambios'], ['no', 'Publicar'], ['si', 'Retirar']], '') }
  const got = await ask({ title: `Cambiar ${some(ids.length, 'libro', 'libros')}`, text: 'Lo que dejes vacío se queda como está en cada libro. Después podrás deshacerlo.', action: 'Aplicar',
    fields: [{ name: 'category', label: 'Categoría', input: f.category }, { name: 'series', label: 'Serie', input: f.series }, { name: 'authors', label: 'Autores, uno en cada línea', input: f.authors }, { name: 'language', label: 'Idioma', input: f.language }, { name: 'hidden', label: 'En la biblioteca', input: f.hidden }],
    act: async v => {
      const body = { ids, ...Object.fromEntries(['category', 'series', 'language'].filter(k => v[k]).map(k => [k, v[k]])), ...(people(v.authors).length ? { authors: people(v.authors) } : {}), ...(v.hidden ? { hidden: v.hidden === 'si' } : {}) }
      if (Object.keys(body).length < 2) throw new Refused(0, 'No has cambiado nada')
      return post('/admin/books/batch', body)
    } , })
  if (!got) return
  categories = null; done(); shelf?.reload()
  toast(some(got.done, 'libro cambiado', 'libros cambiados'), { name: 'Deshacer', run: async () => { try { await post(`/admin/books/batch/${got.undo}/undo`); toast('Deshecho'); shelf?.reload() } catch (e) { trouble(e) } } })
}
datalist('cats2').catch(() => {})

// ---- Sending books

/** Files let go over something. */
function drops(e, run) {
  const has = ev => [...ev.dataTransfer?.types ?? []].includes('Files')
  e.addEventListener('dragover', ev => { if (has(ev)) { ev.preventDefault(); ev.stopPropagation(); e.classList.add('over') } })
  e.addEventListener('dragleave', () => e.classList.remove('over'))
  e.addEventListener('drop', ev => { if (has(ev)) { ev.preventDefault(); ev.stopPropagation(); e.classList.remove('over'); run([...ev.dataTransfer.files]) } })
}
// One let go beside its place must not take the page away.
for (const t of ['dragover', 'drop']) addEventListener(t, e => { if ([...e.dataTransfer?.types ?? []].includes('Files')) { e.preventDefault(); if (t === 'drop' && me && !$('dialog')) upload([...e.dataTransfer.files]) } })

let sending = 0
addEventListener('beforeunload', e => { if (sending) e.preventDefault() })
function upload(first = []) {
  const queue = [], ready = [], lines = new Map()
  let working = false, left = false
  const list = h('div.list', { hidden: true }), pick = h('input', { type: 'file', multiple: true, accept: '.epub,.pdf', hidden: true, onchange: () => { add([...pick.files]); pick.value = '' } })
  const zone = h('div.drop', icon('up'), h('p', 'Arrastra aquí libros en EPUB o PDF'), button('Elegir archivos', () => pick.click()), pick)
  const publish = button('Publicar todos', async () => { const ids = ready.map(b => b.id); for (let i = 0; i < ids.length; i += MOST) await post('/admin/books/batch', { ids: ids.slice(i, i + MOST), hidden: false }); toast(ids.length === 1 ? 'Publicado' : 'Publicados'); box.close() }, { kind: 'main' })
  publish.disabled = true
  const box = h('dialog.box', h('div.stack', h('h2', 'Subir libros'), h('p.quiet', 'No los verá nadie hasta que los publiques.'), zone, list, h('div.ends', button('Cerrar', () => leaveIt(), { kind: 'plain' }), publish)))
  box.style.width = 'min(620px, calc(100vw - 32px))'
  const leaveIt = async () => { if (working && !await ask({ title: '¿Dejar de subir?', text: 'Los que faltan no se subirán.', action: 'Dejar de subir', danger: true })) return; left = true; box.close() }
  function add(files) {
    for (const f of files) {
      const step = h('i'), told = h('div.small.quiet', 'En espera'), more = h('div'), line = h('div', h('div.grow', h('div.cut', f.name), told, h('div.meter', step)), more); step.style.transform = 'scaleX(0)'
      list.append(line); list.hidden = false
      if (!/\.(epub|pdf)$/i.test(f.name)) { told.textContent = 'Solo se admiten libros en EPUB o PDF'; told.className = 'small bad'; step.parentElement.remove(); continue }
      queue.push({ f, line, step, told, more })
    }
    work()
  }
  async function work() {
    if (working) return
    working = true; sending++
    while (queue.length && !left) {
      const { f, line, step, told, more } = queue.shift()
      try {
        const { book, similar } = await send('POST', `/admin/books?name=${enc(f.name)}`, f, s => { step.style.transform = `scaleX(${s})`; told.textContent = s < 1 ? `Enviando, ${Math.round(s * 100)} %` : 'Comprobando' })
        ready.push(book); lines.set(book.id, line); step.parentElement.remove(); publish.disabled = false
        told.textContent = [book.title, book.authors.join(', ')].filter(Boolean).join(', de ') + (similar.length ? `. Se parece a «${similar[0].title}», que ya está.` : '')
        if (similar.length) told.className = 'small bad'
        more.append(button('Revisar', () => { edit(book.id, id => { lines.get(id)?.remove(); lines.delete(id); const at = ready.findIndex(b => b.id === id); if (at >= 0) ready.splice(at, 1); publish.disabled = !ready.length; list.hidden = !list.children.length }) }, { kind: 'plain' }))
      } catch (e) { told.textContent = e.message; told.className = 'small bad'; step.parentElement.remove(); if (e.status === 401) break }
    }
    working = false; sending--
  }
  drops(zone, add); drops(box, add)
  box.addEventListener('cancel', e => { e.preventDefault(); leaveIt() })
  box.addEventListener('close', () => { left = true; box.remove(); if (ready.length) { if (shelf) shelf.reload(); else { now = ''; go() } } })
  document.body.append(box); box.showModal(); if (first.length) add(first)
}

// ---- What people ask for and say

const ANSWERED = { done: 'Hecho', refused: 'Rechazado' }
const KINDS = { broken: 'No se abre o está roto', wrong: 'No es el libro que dice', details: 'Datos equivocados', cover: 'La portada no es esa', other: 'Otra cosa' }
/** Two lists: what waits, and what has been answered. */
function waitingFirst(body, all, line, none) {
  const a = all.filter(x => x.status === 'pending'), z = all.filter(x => x.status !== 'pending')
  fill(body, ...(all.length ? [h('h2', 'Por contestar'), a.length ? h('div.list', a.map(line)) : h('div.card.quiet', 'Nada pendiente.'), ...(z.length ? [h('h2', 'Contestadas'), h('div.list', z.map(line))] : [])] : [none]))
}
function answers(path, x, again, words) {
  const reply = async (status, title) => {
    const t = h('textarea', { rows: 3, maxLength: 500, value: x.reply ?? '' })
    if (await ask({ title, fields: [{ name: 'reply', label: `Respuesta para ${x.username ?? 'quien lo pidió'}, si quieres`, input: t }], action: words[status], act: v => patch(`${path}/${enc(x.id)}`, { status, ...(v.reply ? { reply: v.reply } : {}) }) })) { toast('Contestado'); tally().catch(() => {}); again() }
  }
  return x.status === 'pending' ? h('div.row.wrap', button(words.done, () => reply('done', words.doneTitle), { kind: 'main' }), button(words.refused, () => reply('refused', words.refusedTitle)))
    : button('Volver a abrir', async () => { await patch(`${path}/${enc(x.id)}`, { status: 'pending' }); tally().catch(() => {}); again() }, { kind: 'plain' })
}
async function requests({ body, still, again }) {
  const all = await get('/admin/requests'); if (!still()) return
  waitingFirst(body, all, r => h('div.wrap', h('div.grow', h('div', h('b', r.title), r.kind === 'series' && [' ', h('span.tag', 'Serie entera')]), h('div.small.quiet', [r.authors.join(', '), r.year].filter(Boolean).join(', ')), r.note && h('p', `«${r.note}»`),
    h('div.small.quiet', `${r.username ?? 'Alguien'}, ${ago(r.createdAt)}`, r.status !== 'pending' && `. ${ANSWERED[r.status]}${r.reply ? `: ${r.reply}` : ''}`), r.bookId && h('a.small', { href: `#/libros?libro=${enc(r.bookId)}` }, 'Ver el libro')),
    r.status === 'pending' && h('a.button.plain', { href: `#/libros?q=${enc(r.title)}` }, 'Buscar'), answers('/admin/requests', r, again, { done: 'Conseguido', refused: 'No se puede', doneTitle: `«${r.title}» ya está`, refusedTitle: `No se puede conseguir «${r.title}»` })), blank('Nadie ha pedido libros', 'Cuando alguien pida uno desde la app, saldrá aquí.'))
}
async function reports({ body, still, again }) {
  const all = await get('/admin/reports'); if (!still()) return
  waitingFirst(body, all, r => h('div.wrap', r.book && cover(r.book), h('div.grow', h('b', r.book?.title ?? 'Un libro que ya no está'), h('div', KINDS[r.kind] ?? r.kind), r.note && h('p', `«${r.note}»`), h('div.small.quiet', `${r.username ?? 'Alguien'}, ${ago(r.createdAt)}`, r.status !== 'pending' && `. ${ANSWERED[r.status]}${r.reply ? `: ${r.reply}` : ''}`)),
    r.book && h('a.button.plain', { href: `#/libros?libro=${enc(r.book.id)}` }, 'Abrir el libro'), answers('/admin/reports', r, again, { done: 'Arreglado', refused: 'Está bien así', doneTitle: 'Arreglado', refusedTitle: 'Está bien así' })), blank('Ningún aviso', 'Cuando alguien avise de un libro roto o equivocado, saldrá aquí.'))
}
async function reviews({ head, body, still, again }) {
  const all = await get('/admin/reviews'); if (!still()) return
  const find = h('input', { type: 'search', placeholder: 'Libro, persona o palabras', 'aria-label': 'Buscar reseñas', oninput: () => show() }), out = h('div'); find.style.maxWidth = '300px'
  if (all.length) head.append(find)
  const show = () => {
    const t = plain(find.value), some = all.filter(r => plain(`${r.book?.title ?? ''} ${r.username} ${r.text}`).includes(t))
    out.replaceChildren(some.length ? h('div.list', some.map(r => h('div.wrap', r.book && cover(r.book), h('div.grow', h('b', r.book?.title ?? 'Un libro que ya no está'), h('div.small.quiet', `${r.username}, ${ago(r.updatedAt)}${r.stars ? `. ${r.stars} de 5 estrellas` : ''}`), r.text && h('p', r.text), r.removed && h('span.tag.bad', 'Retirada: solo la ve quien la escribió')),
      button(r.removed ? 'Devolver' : 'Retirar', async () => { await patch(`/admin/reviews/${r.userId}/${enc(r.book?.id ?? '')}`, { removed: !r.removed }); toast(r.removed ? 'Se vuelve a ver' : 'Retirada'); again() }, { kind: r.removed ? '' : 'danger', disabled: !r.book })))) : blank(all.length ? 'Ninguna coincide' : 'Sin reseñas todavía', all.length ? '' : 'Las que escriban en la app saldrán aquí.'))
  }
  fill(body, out); show()
}
const plain = t => t.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().trim()

// ---- People

async function users({ head, body, still, again }) {
  const all = await get('/admin/users'); if (!still()) return
  const password = () => h('input', { type: 'password', autocomplete: 'new-password', minLength: 8, maxLength: 200, required: true })
  head.append(button('Invitar con un código', async () => {
    const { code, expiresAt } = await post('/admin/invites')
    const box = h('dialog.box', h('div.stack', h('h2', 'Invitar'), h('p.quiet', `En la app, que toque «Entrar con un código» y escriba este. Elegirá su propio nombre y contraseña. Vale una vez, hasta el ${day(expiresAt)}.`), h('div.code', code), h('div.ends', button('Copiar', async () => { try { await navigator.clipboard.writeText(code); toast('Copiado') } catch { toast('No se ha podido copiar. Selecciónalo a mano.') } }), button('Listo', () => box.close(), { kind: 'main' }))))
    box.addEventListener('close', () => box.remove()); document.body.append(box); box.showModal()
  }), button('Crear usuario', async () => {
    const name = h('input', { autocomplete: 'off', autocapitalize: 'none', spellcheck: false, required: true }), pass = password(), role = choice([['user', 'Lector'], ['admin', 'Administrador']], 'user')
    if (await ask({ title: 'Crear usuario', action: 'Crear', fields: [{ name: 'username', label: 'Nombre', input: name }, { name: 'password', label: 'Contraseña, de 8 letras o más', input: pass }, { name: 'role', label: 'Puede', input: role }], act: v => post('/admin/users', { ...v, password: pass.value }) })) { toast('Creado'); again() }
  }, { kind: 'main', icon: 'plus' }))
  const change = async (u, what, said) => { await patch(`/admin/users/${u.id}`, what); toast(said); again() }
  fill(body, h('p.quiet.small', some(all.length, 'usuario', 'usuarios')), h('div.list', all.map(u => h('div.wrap', h('div.grow', h('div.row', h('b', u.username), u.role === 'admin' && h('span.tag', 'Administrador'), !u.active && h('span.tag.bad', 'Desactivado'), u.id === me.id && h('span.tag', 'Tú')), h('div.small.quiet', `Entró ${ago(u.lastSeenAt)}. ${some(u.finishedCount, 'libro terminado', 'libros terminados')}. Desde el ${day(u.createdAt)}.`)),
    u.id === me.id ? h('a.button.plain', { href: '#/sistema' }, 'Tu cuenta') : h('div.row.wrap',
      button('Contraseña nueva', async () => { const p = password(); if (await ask({ title: `Contraseña nueva para ${u.username}`, text: 'Se cerrarán todas sus sesiones.', action: 'Cambiar', fields: [{ name: 'password', label: 'Contraseña, de 8 letras o más', input: p }], act: () => patch(`/admin/users/${u.id}`, { password: p.value }) })) toast('Contraseña cambiada') }, { kind: 'plain' }),
      button(u.role === 'admin' ? 'Quitar administración' : 'Hacer administrador', async () => { if (await ask({ title: u.role === 'admin' ? `¿Quitar la administración a ${u.username}?` : `¿Hacer administrador a ${u.username}?`, text: u.role === 'admin' ? 'Seguirá pudiendo leer.' : 'Podrá cambiar libros y usuarios, también a ti.', action: u.role === 'admin' ? 'Quitar' : 'Hacer administrador', act: () => patch(`/admin/users/${u.id}`, { role: u.role === 'admin' ? 'user' : 'admin' }) })) { toast('Cambiado'); again() } }, { kind: 'plain' }),
      button(u.active ? 'Desactivar' : 'Activar', async () => { if (u.active && !await ask({ title: `¿Desactivar a ${u.username}?`, text: 'No podrá entrar. Sus lecturas se conservan.', action: 'Desactivar', danger: true })) return; await change(u, { active: !u.active }, u.active ? 'Desactivado' : 'Activado') }, { kind: 'plain' }),
      button('Borrar', async () => { if (await ask({ title: `¿Borrar a ${u.username}?`, text: 'Se borran también sus lecturas, subrayados y listas. No se puede deshacer.', action: 'Borrar', danger: true, act: () => erase(`/admin/users/${u.id}`) })) { toast('Borrado'); again() } }, { kind: 'plain danger' }))))))
}

// ---- What has been done, and the server itself

async function history_({ head, body, still }) {
  let all = await get('/admin/log'), more = all.length >= 200; if (!still()) return
  const find = h('input', { type: 'search', placeholder: 'Buscar en el registro', 'aria-label': 'Buscar en el registro', oninput: () => show() }), out = h('div.stack'); find.style.maxWidth = '300px'; head.append(find)
  const show = () => {
    const t = plain(find.value), some = all.filter(l => plain(`${l.action} ${l.detail} ${l.username ?? ''}`).includes(t))
    out.replaceChildren(some.length ? h('div.list', some.map(l => h('div', h('div.grow', h('div', h('b', l.action), l.detail && ` ${l.detail}`), h('div.small.quiet', `${l.username ?? 'Un usuario borrado'}, ${moment(l.at)}`))))) : blank(all.length ? 'Nada coincide' : 'Nada todavía', all.length && more ? 'Puede estar en lo más antiguo.' : ''),
      ...(more ? [h('div.empty', button('Ver lo más antiguo', async () => { const old = await get(`/admin/log?before=${all.at(-1).id}`); more = old.length >= 200; all = [...all, ...old]; if (still()) show() }))] : []))
  }
  fill(body, out); show()
}
async function system({ body, still, again }) {
  const [o, about, devices] = await Promise.all([tally(), get('/about'), get('/me/devices')]); if (!still()) return
  const check = h('div.stack')
  const watch = async c => {
    fill(check, h('p.quiet', c.running ? `Revisando ${n(c.done)} de ${n(c.total)}. Se puede seguir usando la biblioteca.` : c.at ? `Última revisión: ${ago(c.at)}. ${o.faults ? some(o.faults, 'libro dañado', 'libros dañados') : 'Ningún libro dañado'}.` : 'Abre todos los libros para ver si se pueden leer.'))
    if (c.running) { const i = h('i'); i.style.transform = `scaleX(${c.total ? c.done / c.total : 0})`; check.append(h('div.meter', i)); await new Promise(r => setTimeout(r, 2000)); if (!still()) return; const v = await tally().catch(() => null); if (!still()) return; o.faults = v?.faults ?? o.faults; watch(v?.check ?? c) }
    else check.append(h('div.row.wrap', button('Revisar los libros', async () => { watch(await post('/admin/check')) }), o.faults ? h('a.button.plain', { href: '#/libros?filter=faults' }, 'Ver los dañados') : null))
  }
  const card = (title, ...x) => h('section.card.stack', h('h2', title), x)
  fill(body, h('div.two',
    card('Copia de seguridad', h('p.quiet', `${o.lastBackup ? `La última es del ${day(`${o.lastBackup}T12:00:00`)}.` : 'No hay ninguna.'} Guarda los usuarios, las lecturas y los cambios, no los archivos de los libros.`), h('div', button('Hacer una copia ahora', async () => { await post('/admin/backup'); toast('Copia hecha'); again() }))),
    card('Carpeta de libros', h('p.quiet', 'Busca libros nuevos y los que ya no están.'), h('div', button('Buscar libros nuevos', async () => { const r = await post('/admin/rescan'); categories = null; toast(r.added || r.updated || r.missing ? `${some(r.added, 'nuevo', 'nuevos')}, ${some(r.updated, 'cambiado', 'cambiados')}, ${some(r.missing, 'desaparecido', 'desaparecidos')}` : 'Todo sigue igual') }))),
    card('Revisión', check),
    card('Servidor', h('div.stack', [['Versión', about.version], ['Base de datos', about.database], ['Hora', moment(about.now)], ['Espacio libre', size(o.freeBytes)]].map(([k, v]) => h('div.row', h('span.grow.quiet', k), h('span.num', String(v)))))),
    card('Tu contraseña', h('p.quiet', 'Al cambiarla se cierran tus sesiones en los demás dispositivos.'), h('div', button('Cambiar la contraseña', async () => {
      const a = h('input', { type: 'password', autocomplete: 'current-password', required: true }), b = h('input', { type: 'password', autocomplete: 'new-password', minLength: 8, maxLength: 200, required: true })
      if (await ask({ title: 'Cambiar la contraseña', action: 'Cambiar', fields: [{ name: 'a', label: 'La de ahora', input: a }, { name: 'b', label: 'La nueva, de 8 letras o más', input: b }], act: () => post('/me/password', { current: a.value, next: b.value }) })) { toast('Contraseña cambiada'); again() }
    }))),
    card('Dispositivos con tu cuenta', h('div.stack', devices.map(d => h('div.row', h('div.grow', h('div', d.device ?? 'Dispositivo sin nombre', d.current && [' ', h('span.tag', 'Este')]), h('div.small.quiet', `Último uso: ${ago(d.usedAt ?? d.createdAt)}`)), !d.current && button('Cerrar sesión', async () => { await erase(`/me/devices/${enc(d.id)}`); toast('Sesión cerrada'); again() }, { kind: 'plain' })))))))
  watch(o.check)
}

// ---- Start

addEventListener('unhandledrejection', e => trouble(e.reason))
;(async () => {
  try { const u = await call('GET', '/me', undefined, '../api/.'); if (u.role === 'admin') { me = u; frame() } else enter() } catch (e) { enter(e.status && e.status !== 401 ? e.message : e.status === 0 ? NO_WAY : '') }
})()
