#!/usr/bin/env python3
"""The PocketBook app and an iPhone (played by this file, straight to the server) changing the same: prueba-sincro.py http://127.0.0.1:8250. Needs `construye.py sim --vigila`."""
import json, os, pathlib, shutil, subprocess, sys, tempfile, time, urllib.error, urllib.request
url = sys.argv[1]; here = pathlib.Path(__file__).resolve().parent; T = pathlib.Path(os.environ.get('LEER_PB', pathlib.Path.home() / '.leer-pb')); out = T / 'build/sim'; exe = out / 'sincro'; bad = []
mu = T / 'src/mupdf-1.26.10-source'; lib = T / 'out-host'
subprocess.run(['g++', '-std=c++17', '-g', f'-I{T}/inc', f'-I{here}/src', '-fsanitize=address,undefined', '-Wl,--wrap=_Z5nowMsv', str(here / 'pruebas/sincro.cpp')] + [str(p) for p in out.glob('*.v.o') if p.name != 'sim.v.o'] + [str(out / 'datos.S.o'), f'{mu}/build/release/libmupdf.a', f'{mu}/build/release/libmupdf-third.a'] + [f'{lib}/lib/lib{x}.a' for x in ('curl', 'mbedtls', 'mbedx509', 'mbedcrypto', 'everest', 'p256m')] + ['-ldl', '-lpthread', '-lm', '-lz', '-o', str(exe)], check=True)
def q(m, p, b=None, t=None):
    r = urllib.request.Request(url + '/leer/api' + p, method=m, data=None if b is None else json.dumps(b).encode(), headers={**({'content-type': 'application/json'} if b is not None else {}), **({'authorization': 'Bearer ' + t} if t else {})})
    try: return json.loads(urllib.request.urlopen(r).read() or b'null')
    except urllib.error.HTTPError as e: return {'fallo': e.code}
def check(n, ok, *more): print('bien:' if ok else 'FALLO:', n, *(more if not ok else ())); bad.append(n) if not ok else None
admin = q('POST', '/auth/login', {'username': 'prueba', 'password': 'prueba-local-123'})['token']; tmp = pathlib.Path(tempfile.mkdtemp()); count = 0
B = [{**b, 'authors': b['authors']} for b in q('GET', '/books?page=0', t=admin)['items']][:4]; X, Y = B[0]['id'], B[1]['id']
slim = lambda b: {k: b[k] for k in ('id', 'title', 'authors', 'category', 'format', 'addedAt')}
now = lambda: int(time.time() * 1000)
for u in q('GET', '/admin/users', t=admin):
    if u['username'].startswith('sincro-'): q('DELETE', f"/admin/users/{u['id']}", t=admin)
def person():
    global count; count += 1; n = f'sincro-{count}'; q('POST', '/admin/users', {'username': n, 'password': 'prueba-local-123', 'role': 'user'}, admin); r = q('POST', '/auth/login', {'username': n, 'password': 'prueba-local-123'}); return r['token'], r['user']['id']
P = subprocess.Popen([str(exe)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env={**os.environ, 'ASAN_OPTIONS': 'detect_leaks=0'})
def do(c, **k): P.stdin.write(json.dumps({'c': c, **k}) + '\n'); P.stdin.flush(); return json.loads(P.stdout.readline())
def begin(name, ms=0): t, n = person(); do('reloj', ms=ms); do('red', si=True); do('casa', d=str(tmp / name)); do('quien', server=url, token=t, n=n); return t, n
def at(l, p, when=None, fin=False): return {'location': l, 'progress': p, 'updatedAt': when or now(), 'finished': fin}
own = lambda t: q('GET', '/own', t=t)

for name, ms in (('atrasado', -400 * 86400000), ('adelantado', 90 * 86400000)):
    t, _ = begin(name, ms); q('PUT', f'/progress/{X}', at('iphone', .2, now() - 60000), t); do('sitio', id=X, l='pocket', p=.5); do('sync'); p = q('GET', f'/progress/{X}', t=t)
    check(f'reloj {name}: lo leído ahora llega', p.get('location') == 'pocket' and abs(p['updatedAt'] - now()) < 60000, p)
    time.sleep(.01); q('PUT', f'/progress/{X}', at('iphone2', .6, now() + 50), t); r = do('abre', id=X); check(f'reloj {name}: lo que sigue el iPhone llega aquí', r['now'].get('location') == 'iphone2' and r['before'].get('location') == 'pocket', r)
t, _ = begin('lejos'); q('PUT', f'/progress/{X}', at('uno', .1), t); do('abre', id=X); do('red', si=False); do('sitio', id=X, l='pocket', p=.2); time.sleep(.02)
do('reloj', ms=1000); q('PUT', f'/progress/{X}', at('iphone', 1, fin=True), t); time.sleep(.02); do('sitio', id=X, l='pocket2', p=.3); do('red', si=True); do('sync'); p = q('GET', f'/progress/{X}', t=t); check('terminado en el iPhone sigue terminado', p['finished'] and p['location'] == 'pocket2', p)
r = do('abre', id=X); check('se ofrece volver a donde llegó el iPhone', r['before'].get('location') == 'iphone', r)
t, _ = begin('pierde'); do('red', si=False); do('sitio', id=X, l='pocket', p=.7); time.sleep(.02); q('PUT', f'/progress/{X}', at('iphone', .1, now() + 1000), t); do('red', si=True); do('sync'); r = do('abre', id=X); check('el sitio que pierde se ofrece al abrir', r['now'].get('location') == 'iphone' and r['before'].get('location') == 'pocket', r)

for cut in ('sync', 'marcas'):
    t, n = begin('cuenta-' + cut); do('quiero', b=slim(B[0]), si=True); do('red', si=False); do('sitio', id=X, l='de A', p=.5); do('marca', m={'id': 'aaaaaaaa-1111-4111-8111-' + ('0' * 11) + str(len(cut)), 'bookId': X, 'location': 'l', 'label': 'de A', 'createdAt': now()}); do('leido', b=slim(B[0])); do('red', si=True)
    t2, n2 = person(); do(cut, id=X, ya=True); do('quien', server=url, token=t2, n=n2); do('sync'); s = do('di'); o = own(t2).get('data') or {}
    check(f'cambio de cuenta a mitad ({cut}): nada de una pasa a la otra', not s['places'] and not s['marks'].get(X) and not o.get('wished') and 'fallo' in q('GET', f'/progress/{X}', t=t2) and s['token'] == t2, s, o)
    do('quien', server=url, token=t, n=n); do('sync'); check('y lo de la primera llega al volver', q('GET', f'/progress/{X}', t=t).get('location') == 'de A' and len(q('GET', f'/books/{X}/bookmarks', t=t)) == 1)

t, _ = begin('roto'); [do('quiero', b=slim(b), si=True) for b in B[:3]]; d = next((tmp / 'roto').glob('usuario-*/suyo.json')) if len(list((tmp / 'roto').glob('usuario-*/suyo.json'))) == 1 else max((tmp / 'roto').glob('usuario-*/suyo.json'), key=lambda f: f.stat().st_mtime)
d.write_text('{"wish'); do('casa', d=str(tmp / 'roto')); do('sync'); check('archivo roto aquí: nada se borra en el servidor', len(own(t)['data']['wished']) == 3 and len(do('di')['own']['wished']) == 3)

t, _ = begin('junto'); do('opina', b=slim(B[0]), o={'liked': True}); do('plan', id=X, u='2027-03-01'); a = own(t); do('red', si=False); do('opina', b=slim(B[0]), o={'liked': True, 'text': 'Desde el pocket'}); do('quiero', b=slim(B[1]), si=True)
o = json.loads(json.dumps(a['data'])); o['opinions'][X]['stars'] = 4; o['wished'].insert(0, slim(B[2])); o['words'] = [{'id': 'w1', 'text': 'faro', 'sentence': '', 'bookId': X, 'bookTitle': 'T', 'savedAt': now(), 'known': False}]; o.pop('plans'); q('PUT', '/own', {'base': a['version'], 'data': o}, t)
do('red', si=True); do('sync'); z = own(t)['data']; check('estrellas de uno y texto del otro', z['opinions'][X]['stars'] == 4 and z['opinions'][X]['text'] == 'Desde el pocket' and z['opinions'][X]['liked'], z['opinions'])
check('una app vieja no se lleva los planes', z['plans'][X]['until'] == '2027-03-01'); check('lo añadido en los dos', {b['id'] for b in z['wished']} == {B[1]['id'], B[2]['id']} and len(z['words']) == 1); v = own(t)['version']; [do('sync') for _ in range(3)]; check('y no se sigue mandando', own(t)['version'] == v)
a = own(t); o = a['data']; o['plans'][X]['set'] = now() + 9e9; q('PUT', '/own', {'base': a['version'], 'data': o}, t); do('sync'); do('plan', id=X, u=''); check('quitar un plan puesto con el reloj adelantado', own(t)['data']['plans'][X]['until'] == '')

t, _ = begin('marcas'); m = {'id': 'bbbbbbbb-1111-4111-8111-000000000001', 'bookId': X, 'location': 'l', 'label': 'x', 'createdAt': now()}; do('marca', m=m); do('sync'); do('red', si=False); do('desmarca', b=X, id=m['id']); do('marca', m=m); do('red', si=True); do('sync'); check('quitar y volver a poner una marca sin conexión', len(q('GET', f'/books/{X}/bookmarks', t=t)) == 1)
P.stdin.close(); P.wait(); shutil.rmtree(tmp)
for u in q('GET', '/admin/users', t=admin):
    if u['username'].startswith('sincro-'): q('DELETE', f"/admin/users/{u['id']}", t=admin)
print('TODO BIEN' if not bad else f'{len(bad)} FALLOS'); sys.exit(bool(bad))
