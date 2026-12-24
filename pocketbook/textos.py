#!/usr/bin/env python3
"""Every text of the app has to be in the six languages, there or in those of the iPhone."""
import glob, json, pathlib, re, sys
h = pathlib.Path(__file__).resolve().parent; k = set(); R = lambda n: (h / 'src' / n).read_text()
for f in glob.glob(str(h / 'src/*.cpp')): k |= set(re.findall(r'\btr\("((?:[^"\\]|\\.)+)"', open(f).read()))
a = R('ask.cpp'); k |= {x for x in re.findall(r'"([^"]+)"', a[a.index('CAUSES = {'):a.index('string causeName')]) if re.search('[A-ZÁÉ¿]', x)}
k |= set(re.findall(r'\{\{?"([A-ZÉ][^"]+)", \{"', R('mine.cpp'))) | set(re.findall(r'\{"[a-z0-9-]+", "([^"]+)", [a-z]', R('tabs.cpp'))) | set(re.findall(r'\{"[a-z-]+", "([A-Z][a-z]+)"\}', R('ui.cpp'))) | set(re.findall(r'"([^"]*(?:enero|ene feb)[^"]*)"', R('base.cpp'))) | {'La del libro', 'Todo', 'Que enganche', 'Ligero', 'Que emocione', 'Para pensar', 'Para aprender'}
# Tables of names: {"key", "Text"}
for n in ('care.cpp', 'more.cpp', 'reader.cpp'): k |= set(re.findall(r'\{"[a-z-]+", "([A-ZÁÉÍÓÚ][^"]+)"\}', R(n)))
# What the server answers and writes in its log is said through tr() too.
for f in (h.parent / 'server/src').rglob('*.ts'):
    t = f.read_text() if '.test.' not in f.name else ''; k |= set(re.findall(r"(?:HttpError\(\d+, |ValidationError\(|message: )'([^']+)'", t)); k |= {re.sub(r'\$\{[^}]*\}', '{}', x) for x in re.findall(r'(?:HttpError\(\d+, |ValidationError\()`([^`]+)`', t)}; k |= {x for l in re.findall(r"\blog\(req, ([^,]+)", t) for x in re.findall(r"'([^']+)'", l)}
k -= {'enero', 'Literata'}; bad = 0
for l in ('en', 'de', 'fr', 'it', 'pt', 'ca'):
    d = json.loads((h.parent / f'ios/Leer/Idiomas/{l}.json').read_text()); p = h / f'res/{l}.json'; d.update(json.loads(p.read_text()) if p.exists() else {})
    for x in sorted(k):
        if x not in d: print(l, 'falta', x); bad += 1
        elif x.count('{}') != d[x].count('{}'): print(l, 'huecos', x); bad += 1
print(len(k), 'textos,', bad, 'fallos'); sys.exit(bad > 0)
