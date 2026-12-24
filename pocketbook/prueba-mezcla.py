#!/usr/bin/env python3
"""The iPhone and the PocketBook put together what two devices changed: both have to end up with the same. Needs `construye.py sim --vigila` and swift."""
import copy, json, os, pathlib, random, subprocess, sys
here = pathlib.Path(__file__).resolve().parent; T = pathlib.Path(os.environ.get('LEER_PB', pathlib.Path.home() / '.leer-pb')); out = T / 'build' / 'sim'
times = int(sys.argv[1]) if len(sys.argv) > 1 else 3000; r = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 7)
book = lambda i: {'id': i, 'title': 'T ' + i, 'authors': ['Ana'], 'category': 'C', 'format': 'epub', 'addedAt': 5}
books = [book(f'b{i}') for i in range(5)]; NAMES = ['Verano', 'verano', 'Otoño', '¡Otoño!', 'Playa']; WORDS = ['Faro', 'faro', 'Ñu', 'ñu', 'año', 'ano']
empty = lambda: {'app': 'leer-copia', 'version': 1, 'lists': [], 'opinions': {}, 'words': [], 'wished': [], 'hidden': [], 'days': {}, 'finished': []}
n = 0
def fresh():
    global n; n += 1; return n
def change(o, old):
    """One thing a person may do in either app. An old app knows nothing of plans nor of tastes."""
    k = r.randrange(16); b = copy.deepcopy(r.choice(books)); w = o['words']; l = o['lists']
    if k < 2: o['wished'] = [b] + [x for x in o['wished'] if x['id'] != b['id']]
    elif k == 2: o['wished'] = [x for x in o['wished'] if x['id'] != b['id']]
    elif k == 3: o['hidden'] = [x for x in o['hidden'] if x != b['id']] + ([b['id']] if r.random() < .7 else [])
    elif k == 4: l.append({'id': f'l{fresh()}', 'name': r.choice(NAMES), 'books': [b] if r.random() < .5 else []})
    elif k == 5 and l: l.pop(r.randrange(len(l)))
    elif k == 6 and l: r.choice(l)['name'] = r.choice(NAMES)
    elif k == 7 and l: x = r.choice(l); x['books'] = [b] + [y for y in x['books'] if y['id'] != b['id']]
    elif k == 8 and l: x = r.choice(l); x['books'] = [y for y in x['books'] if y['id'] != b['id']]
    elif k in (9, 10):
        p = o['opinions'].setdefault(b['id'], {'stars': 0, 'text': ''}); a = r.randrange(5)
        if a == 0: p['stars'] = r.randrange(6)
        elif a == 1: p['text'] = r.choice(['', 'Bien', 'Mal'])
        elif a == 2: p['liked'] = r.random() < .5; p['book'] = b
        elif a == 3: p.pop('liked', 0); p.pop('book', 0)
        else: p['shared'] = True
        if not p['stars'] and not p['text']: p.pop('shared', 0)
        if not p['stars'] and not p['text'] and 'liked' not in p: del o['opinions'][b['id']]
    elif k == 11:
        t = r.choice(WORDS)
        if not any(x['bookId'] == b['id'] and x['text'].lower() == t.lower() for x in w): w.insert(0, {'id': f'w{fresh()}', 'text': t, 'sentence': 'S', 'bookId': b['id'], 'bookTitle': b['title'], 'savedAt': n, 'known': False, 'location': '{}'})
    elif k == 12 and w: x = r.choice(w); x['known'] = not x['known']
    elif k == 13 and w: w.pop(r.randrange(len(w)))
    elif k == 14: x = {'book': b, 'day': f'2026-01-0{r.randrange(1, 4)}'}; o['finished'] += [x] if x not in o['finished'] else []
    elif not old and r.random() < .3: o['likings'] = {'genres': [r.choice(['negra', 'humor'])], 'avoided': [], 'authors': [], 'moods': [], 'lengths': [], 'languages': [], 'lean': {}}
    elif not old: o.setdefault('plans', {})[b['id']] = {'until': r.choice(['', '2027-01-05']), 'since': '2026-12-01', 'from': 0.25, 'set': r.randrange(1, 6)}
cases = []
for _ in range(times):
    was = empty(); [change(was, False) for _ in range(r.randrange(14))]; was['words'].sort(key=lambda x: -x['savedAt'])
    mine, theirs, old = copy.deepcopy(was), copy.deepcopy(was), r.random() < .2
    for _ in range(r.randrange(6)): change(mine, False)
    for _ in range(r.randrange(6)): change(theirs, old)
    if old: theirs.pop('plans', 0); theirs.pop('likings', 0)
    if r.random() < .2: r.shuffle(theirs['wished'])
    cases.append({'mine': mine, 'theirs': theirs, 'was': None if r.random() < .15 else was})
f = out / 'mezcla.txt'; f.write_text(''.join(json.dumps(c, ensure_ascii=False) + '\n' for c in cases)); exe = out / 'mezcla'
mu = T / 'src/mupdf-1.26.10-source'; lib = T / 'out-host'; objs = [str(p) for p in out.glob('*.v.o') if p.name != 'sim.v.o']
subprocess.run(['g++', '-std=c++17', '-g', f'-I{T}/inc', f'-I{here}/src', '-fsanitize=address,undefined', str(here / 'pruebas/mezcla.cpp')] + objs + [str(out / 'datos.S.o'), f'{mu}/build/release/libmupdf.a', f'{mu}/build/release/libmupdf-third.a'] + [f'{lib}/lib/lib{x}.a' for x in ('curl', 'mbedtls', 'mbedx509', 'mbedcrypto', 'everest', 'p256m')] + ['-ldl', '-lpthread', '-lm', '-lz', '-o', str(exe)], check=True)
pb = [json.loads(x) for x in subprocess.run([str(exe)], stdin=f.open(), capture_output=True, text=True, check=True).stdout.splitlines()]
scratch = os.environ.get('LEER_SWIFT'); subprocess.run(['swift', 'test', '--filter', 'MezclaTests'] + (['--scratch-path', scratch] if scratch else []), cwd=here.parent / 'ios/Core', env={**os.environ, 'LEER_CASOS': str(f)}, check=True, capture_output=True)
ip = [json.loads(x) for x in pathlib.Path(str(f) + '.iphone').read_text().splitlines()]
def seen(o): return {**{k: v for k, v in o.items() if v not in (None, {})}, 'opinions': o['opinions']}
bad = [i for i in range(len(cases)) if seen(pb[i]) != seen(ip[i])]
for i in bad[:3]:
    for k in sorted(set(pb[i]) | set(ip[i])):
        if seen(pb[i]).get(k) != seen(ip[i]).get(k): print(f'{i} {k}\n  era     {(cases[i]["was"] or {}).get(k)}\n  aquí    {cases[i]["mine"].get(k)}\n  allí    {cases[i]["theirs"].get(k)}\n  pocket  {pb[i].get(k)}\n  iphone  {ip[i].get(k)}')
print(f'{len(cases)} casos, {len(bad)} distintos'); sys.exit(1 if bad or len(pb) != len(ip) else 0)
