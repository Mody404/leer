#!/usr/bin/env python3
"""Drives the app for this computer against a server with the made-up library: prueba.py http://127.0.0.1:8199 [folder for the pictures]"""
import re, concurrent.futures as cf, json, os, pathlib, shutil, subprocess, sys, tempfile, urllib.request, zipfile
url = sys.argv[1]; out = pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else tempfile.mkdtemp()).resolve(); out.mkdir(parents=True, exist_ok=True)
T = pathlib.Path(os.environ.get('LEER_PB', pathlib.Path.home() / '.leer-pb')) / 'build/sim'; sim = T / 'leer-sim-vigila' if (T / 'leer-sim-vigila').exists() else T / 'leer-sim'; bad = []
def q(m, p, b=None, t=None):
    h = {**({'content-type': 'application/json'} if b is not None else {}), **({'authorization': 'Bearer ' + t} if t else {})}
    return json.load(urllib.request.urlopen(urllib.request.Request(url + '/leer/api' + p, method=m, data=None if b is None else json.dumps(b).encode(), headers=h)))
def check(n, ok): print('bien:' if ok else 'FALLO:', n); bad.append(n) if not ok else None
def run(name, home, script, **env):
    d = out / name; d.mkdir(exist_ok=True); r = subprocess.run([str(sim)], input=script, text=True, capture_output=True, cwd=d, timeout=100, env={**os.environ, 'LEER_CASA': str(out / home), 'ASAN_OPTIONS': 'detect_leaks=0', **env}); lost = [l for l in (r.stdout + r.stderr).splitlines() if 'FALLO' in l or 'ERROR' in l or 'runtime error' in l]
    print(name, 'bien' if not lost and r.returncode == 0 else f'MAL {r.returncode} {lost[:4]}'); bad.append(name) if lost or r.returncode else None
def enter(u, p='prueba-local-123'): return f'toca libros.ejemplo.com\nescribe {url}\nintro\nescribe {u}\nintro\nescribe {p}\nintro\nespera 900\nve Biblioteca\n'
admin = q('POST', '/auth/login', {'username': 'prueba', 'password': 'prueba-local-123'})['token']; people = ['pb-uno', 'pb-dos', 'pb-tres']
for u in q('GET', '/admin/users', t=admin):
    if u['username'] in people: q('DELETE', f"/admin/users/{u['id']}", t=admin)
for u in people: q('POST', '/admin/users', {'username': u, 'password': 'prueba-local-123', 'role': 'user'}, admin)
tok = {u: q('POST', '/auth/login', {'username': u, 'password': 'prueba-local-123'})['token'] for u in people}; books = {b['title']: b for b in q('GET', '/books?page=0', t=admin)['items']}
for h in ('a', 'b', 'c', 'd', 'e', 'f', 'g'): shutil.rmtree(out / h, ignore_errors=True)
one = enter('pb-uno') + 'toca Biblioteca\nespera 700\ntoca El faro\nespera 700\ntoca Leer\nespera 1500\nve Página 1 de\n' + 'tecla sig\n' * 7 + 'foto lee.png\nmanten @300,400\nfoto palabra.png\ntoca Abc #3\nmanten @500,600\ntoca Guardar\nmanten @300,700\ntoca Nota\nescribe Una nota\ntoca Guardar\nfoto subrayado.png\ntoca @500,50\ntoca @910,45\nespera 900\n'
two = enter('pb-dos') + 'toca Biblioteca\nespera 700\ntoca Marea baja\nespera 700\ntoca Me gusta\narrastra 500,850 500,200\nfoto ficha.png\ntoca @75,30\ntoca Tus listas\ntoca Crear una lista\nescribe Verano\nintro\nve Verano\narrastra 500,800 500,300\ntoca Duelo de libros\nespera 900\nfoto duelo.png\nve 1 de\ntoca @75,30\ntoca @75,30\ntoca Pedir y\nespera 500\ntoca Avisar de un libro\nespera 500\ntoca Título, autor o serie\nescribe zarzal\nintro\nespera 700\ntoca Zarzal\ntoca La portada\nfoto aviso.png\ntoca Se ve borrosa\ntoca Enviar el aviso\nespera 900\nve ¿Qué libro es?\n'
three = enter('pb-tres') + 'toca Biblioteca\nespera 700\ntoca El largo invierno\nespera 700\ntoca Leer\nespera 1500\ntoca @500,500\ntoca @770,45\nescribe faro\nintro\nespera 900\nfoto busca.png\ntecla atras\ntoca @500,500\ntoca @944,45\ntoca Ir a…\nescribe 100\nintro\nespera 500\nfoto final.png\n' + 'tecla sig\n' * 4 + 've Has terminado\nfoto fin.png\ntoca Cerrar el libro\nespera 900\n'
with cf.ThreadPoolExecutor(3) as ex: list(ex.map(lambda a: run(*a), [('uno', 'a', one), ('dos', 'c', two), ('tres', 'd', three)]))
f = books['El faro']['id']; p = q('GET', f'/progress/{f}', t=tok['pb-uno']); m = q('GET', f'/books/{f}/bookmarks', t=tok['pb-uno']); l = json.loads(p['location']); print(json.dumps(p, ensure_ascii=False)[:300])
check('el sitio llega al servidor', p['progress'] > .1 and l['href'].endswith('html') and 0 < l['locations']['totalProgression'] < 1)
check('subrayado y nota', [x.get('color') for x in m] == ['azul', 'amarillo'] and m[1]['note'] == 'Una nota'); check('palabra guardada', len(q('GET', '/own', t=tok['pb-uno'])['data']['words']) == 1)
o = q('GET', '/own', t=tok['pb-dos'])['data']; check('lista y opinión', o['lists'][0]['name'] == 'Verano' and o['opinions'][books['Marea baja']['id']]['liked'] is True); r = q('GET', '/reports', t=tok['pb-dos']); check('aviso', len(r) == 1 and r[0]['kind'] == 'cover' and 'borrosa' in r[0].get('note', ''))
check('terminado', q('GET', f"/progress/{books['El largo invierno']['id']}", t=tok['pb-tres'])['finished'] and len(q('GET', '/own', t=tok['pb-tres'])['data']['finished']) == 1)
# Two devices change different things while one of them has no connection: nothing is lost.
run('aparte', 'c', 'toca Biblioteca\ntoca Tus listas\ntoca Crear una lista\nescribe Otoño\nintro\nve Otoño\n', LEER_SIN_RED='1')
v = q('GET', '/own', t=tok['pb-dos']); check('sin red no llega la lista', len(v['data']['lists']) == 1); v['data']['wished'] = [{'id': books['Zarzal']['id'], 'title': 'Zarzal', 'authors': ['Eva Sanz'], 'format': 'epub', 'nuevo': 1}]; v['data']['lists'][0]['name'] = 'Verano azul'; q('PUT', '/own', {'base': v['version'], 'data': v['data']}, tok['pb-dos'])
code = q('POST', '/me/code', {}, tok['pb-tres'])['code']
with cf.ThreadPoolExecutor(4) as ex: list(ex.map(lambda a: run(*a), [('junta', 'c', 'espera 1500\ntoca Biblioteca\ntoca Tus listas\nve Otoño\nve Verano azul\nfoto junta.png\n'),
    ('codigo', 'e', f'toca libros.ejemplo.com\nescribe {url}\nintro\ntecla atras\ntoca Entrar con un código\nfoto entra.png\ntoca K7QM\nescribe {code}\nintro\nespera 900\nve Biblioteca\n'),
    ('recomienda', 'f', enter('pb-uno') + 'toca Biblioteca\nespera 700\nmanten Zarzal\ntoca Recomendar a alguien\nespera 600\nfoto gente.png\ntoca pb-dos\nfoto recomienda.png\ntoca Enviar\nespera 700\n'),
    ('lleva', 'g', enter('prueba') + 'toca @910,45\nespera 500\nfoto cuenta.png\ntoca Administración\nespera 500\nfoto lleva.png\ntoca Avisos de los lectores\nespera 600\nve Zarzal\nfoto avisos.png\n')]))
n = q('GET', '/own', t=tok['pb-dos'])['data']; check('las dos cosas se juntan', sorted(x['name'] for x in n['lists']) == ['Otoño', 'Verano azul'] and n['wished'][0].get('nuevo') == 1); r = q('GET', '/recommendations', t=tok['pb-dos']); check('recomendación', len(r) == 1 and r[0]['from'] == 'pb-uno')
# The same person on another device goes on where they were, and what the first one reads without a connection arrives later.
run('otro', 'b', enter('pb-uno') + 'espera 500\nfoto inicio.png\ntoca Continuar\nespera 1800\nfoto sigue.png\nve 44 %\ntoca @500,500\ntoca Índice\ntoca Subrayados\nve Una nota\nfoto notas.png\n')
run('sinred', 'a', 'toca Continuar\nespera 600\n' + 'tecla sig\n' * 5 + 'foto sinred.png\ntoca @500,500\ntoca @75,40\n', LEER_SIN_RED='1'); check('sin red no llega', q('GET', f'/progress/{f}', t=tok['pb-uno'])['updatedAt'] == p['updatedAt'])
run('vuelve', 'a', 'espera 1500\n'); n = q('GET', f'/progress/{f}', t=tok['pb-uno']); check('al volver la red se envía', n['progress'] > p['progress'])
# The place does not move for trying sizes, a word broken at the end of a line is whole, and what was finished goes on finished.
def here(h): return json.loads(json.load(open(next((out / h).rglob('sitios.json'))))[w0]['location'])['locations']['totalProgression']
w0 = books['El largo invierno']['id']; shutil.rmtree(out / 'm', ignore_errors=True); size = lambda n, up: 'tecla menu\ntoca Ajustes\n' + f'toca @{897 if up else 692},455\n' * n + 'tecla atras\n'
run('sitio', 'm', enter('pb-dos') + 'toca Biblioteca\nespera 700\ntoca El largo invierno\nespera 700\ntoca Leer\nespera 1500\n' + 'tecla sig\n' * 9 + 'foto antes.png\ntecla atras\nespera 600\n'); a0 = here('m')
run('sitio', 'm', 'toca Continuar\nespera 1200\n' + size(4, True) + 'foto grande.png\n' + size(6, False) + size(2, True) + 'foto igual.png\ntecla sig\ntecla ant\ntecla menu\ntoca @770,45\nescribe nevaba. bartolome, desacostumbrado a las conversaciones, respondia con monosilabos\nintro\nespera 1500\nnove Nada con\nfoto frase.png\ntecla atras\ntecla atras\nespera 600\n'); check('probar tamaños no mueve el sitio', abs(here('m') - a0) < 1e-6)
# What the reader chooses goes before what the book says: with styles of its own, the page is the same one.
cf0 = next((out / 'm').rglob('ajustes.json')); cj = json.loads(cf0.read_text()); cj.setdefault('lector', {}).update(font='Literata', spacing=1.5, align=2, paragraphs=.5); cf0.write_text(json.dumps(cj))
look = 'toca Continuar\nespera 1200\nfoto {}.png\ntecla atras\nespera 300\n'; run('margen', 'm', look.format('margen-uno')); e = next((out / 'm').rglob(f'{w0}.epub')); had = zipfile.ZipFile(e); inside = [(i, had.read(i)) for i in had.infolist()]
with zipfile.ZipFile(e, 'w') as z:
    for i, b in inside: z.writestr(i, b.replace(b'</head>', b'<style>@page{margin:9pt}body.suyo{margin:3px 5pt;padding:4px}.suyo p{font-family:serif;line-height:3;text-align:center;margin-bottom:4em}</style></head>').replace(b'<body', b'<body class="suyo"') if i.filename.endswith('html') else b)
run('margen', 'm', look.format('margen-dos')); one, two = (next(out.rglob(f'margen-{n}.png')).read_bytes() for n in ('uno', 'dos')); check('manda lo que elige quien lee', one == two)
# One word marked is marked where it is, and not on every page that has it.
place = json.loads(json.load(open(next((out / 'm').rglob('sitios.json'))))[w0]['location']); pic = lambda n: next(out.rglob(f'{n}.png')).read_bytes()
def marked(name, p, before):
    r = q('PUT', '/bookmarks/prueba-una-palabra', {'id': 'prueba-una-palabra', 'bookId': w0, 'text': 'la', 'color': 'amarillo', 'note': '', 'label': '', 'createdAt': 1, 'location': json.dumps({**place, 'locations': {'progression': p}, 'text': {'before': before, 'highlight': 'la', 'after': ''}})}, tok['pb-dos']); run('margen', 'm', look.format(name)); q('DELETE', '/bookmarks/prueba-una-palabra', t=tok['pb-dos']); return pic(name) != two
at0 = place['locations']['progression']; check('una palabra de otra página no se subraya aquí', not marked('lejos', 1 - round(at0), 'esto no sale en ninguna parte: ')); check('la de esta página sí', marked('cerca', at0, ''))
# The letters that ours lack are taken from others: two of them that were missing would look the same.
def written(a):
    n, x = a; h = f'letras-{n}'; shutil.rmtree(out / h, ignore_errors=True); shutil.copytree(out / 'm', out / h)
    with zipfile.ZipFile(next((out / h).rglob(f'{w0}.epub')), 'w') as z:
        for i, b in inside: z.writestr(i, re.sub(rb'(?s)(<body[^>]*>).*</body>', lambda m: m[1] + f'<p>{x * 9}</p></body>'.encode(), b) if i.filename.endswith('html') else b)
    run(h, h, look.format(h), LEER_SIN_RED='1'); r = next((out / h).rglob(f'{h}.png')).read_bytes(); shutil.rmtree(out / h); return r
pairs = ['ἀἐ', 'שב', 'عب', '漢字', 'あね', '한글', 'กข', 'कख', '★☎', '😀👍']
with cf.ThreadPoolExecutor(5) as ex: seen = list(ex.map(written, [(f'{i}{j}', c) for i, two_ in enumerate(pairs) for j, c in enumerate(two_)]))
for i, x in enumerate(pairs): check(f'se dibujan {x}', seen[2 * i] != seen[2 * i + 1])
# The logo on opening: it covers the app, a touch goes past it and does nothing else, and it goes by itself.
run('intro', 'm', 'nove Leyendo\nfoto intro.png\ntoca @500,440\nespera 200\nve Leyendo\nfoto tras.png\n', LEER_INTRO='1'); run('intro', 'm', 'nove Leyendo\nespera 2300\nve Leyendo\n', LEER_INTRO='1')
# Several downloads at once, a day to finish by, two accounts on one device, a book sent from it, and what the reader knows of the book.
for h in ('h', 'i', 'j', 'k', 'l', 'm'): shutil.rmtree(out / h, ignore_errors=True)
sent = out / 'k/copias'; sent.mkdir(parents=True, exist_ok=True); req = urllib.request.Request(f"{url}/leer/api/books/{books['Marea baja']['id']}/file", headers={'authorization': 'Bearer ' + admin}); (sent / 'Prueba enviada.epub').write_bytes(urllib.request.urlopen(req).read())
faro = 'toca Biblioteca\nespera 700\ntoca El faro\nespera 700\n'; read = faro + 'toca Leer\nespera 1500\n' + 'tecla sig\n' * 2
with cf.ThreadPoolExecutor(5) as ex: list(ex.map(lambda a: run(*a), [
    ('cola', 'h', enter('pb-dos') + 'toca Biblioteca\nespera 700\ntoca @944,45\ntoca Elegir varios libros\ntoca Bajamar\ntoca Zarzal\ntoca Zócalo\nve 3 elegidos\nfoto varios.png\ntoca Descargar\nespera 2500\ntoca Descargas\nve 3 libros\nfoto cola.png\n'),
    ('plan', 'i', enter('pb-tres') + faro + 'toca @944,45\ntoca Terminar para un día\ntoca 1 semana\ntoca Guardar\nespera 900\nve Hoy, hasta el\nfoto plan.png\n'),
    ('cuentas', 'j', enter('pb-uno') + 'toca @910,45\ntoca Cuentas de este dispositivo\ntoca Añadir otra cuenta\n' + 'toca @500,555\nescribe pb-dos\nintro\nescribe prueba-local-123\nintro\nespera 900\nve Biblioteca\ntoca @910,45\nve pb-dos\ntoca Cuentas de este dispositivo\nfoto cuentas.png\ntoca pb-uno\ntoca Entrar\nespera 900\nve Biblioteca\ntoca @910,45\nve pb-uno\n'),
    ('sube', 'k', enter('prueba') + 'toca @910,45\nespera 500\ntoca Administración\nespera 500\ntoca Subir libros\ntoca Prueba enviada\ntoca Subir #2\nespera 1500\nve Llega oculto\ntoca Revisarlo\nespera 700\nfoto edita.png\n'),
    ('lector', 'l', enter('pb-tres') + read + 'manten @300,500\ntoca Más\ntoca ¿Quién es?\nespera 700\nve La primera vez\ntecla atras\ntoca @500,500\ntoca @944,45\ntoca Personajes y lugares\nespera 700\nve Clara\ntecla atras\ntoca Ajustes\ntoca + Nuevo perfil\nescribe Playa\nintro\nve Playa\narrastra 500,900 500,300\narrastra 500,900 500,300\ntoca Girada a la derecha\ntecla atras\nespera 1200\nfoto girada.png\n' + 'tecla sig\n' * 3 + 'tecla ant\nfoto girada2.png\n'),
    ('teclado', 'm', enter('pb-uno') + 'toca Biblioteca\nespera 700\ntoca Título, autor o serie\nescribe fa\ntoca 123\ntoca #+=\nve €\ntoca abc\nfoto teclado.png\ntecla atras\nnove espacio\nve fa\ntoca avisar\nespera 700\ntoca Título, autor o serie\nescribe zo\nnove Series incompletas\ntecla atras\nve Series incompletas\ntecla atras\ntoca Recap\nespera 700\ntoca Tu perfil de lector\nespera 900\nfoto perfil.png\n')]))
kept = json.load(open(next((out / 'h').rglob('descargas.json')))); check('se descargan los tres', {books[t]['id'] for t in ('Bajamar', 'Zarzal', 'Zócalo')} <= set(kept)); w = q('GET', '/own', t=tok['pb-tres'])['data'].get('plans', {}); check('plan guardado', w.get(f, {}).get('until', '') > w.get(f, {}).get('since', 'z'))
new = q('GET', '/admin/books?filter=sent', t=admin)['items']; check('libro subido y oculto', len(new) == 1 and new[0]['state'] == 'hidden')
for b in new: urllib.request.urlopen(urllib.request.Request(f"{url}/leer/api/admin/books/{b['id']}", method='DELETE', headers={'authorization': 'Bearer ' + admin}))
json.dump(q('GET', '/own', t=tok['pb-tres'])['data'], open(out / 'tres.json', 'w')); json.dump(o, open(out / 'dos.json', 'w')); json.dump(q('GET', '/own', t=tok['pb-uno'])['data'], open(out / 'uno.json', 'w')); json.dump(m, open(out / 'marcas.json', 'w'))
print('fallos:', bad or 'ninguno'); sys.exit(bool(bad))
