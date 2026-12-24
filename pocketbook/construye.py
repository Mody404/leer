#!/usr/bin/env python3
"""Builds the app. `sim`: for this computer, driven by a script. `arm`: Ratona.app, for the PocketBook. Needs the tools in LEER_PB (see README)."""
import os, pathlib, subprocess, sys, concurrent.futures as cf
here = pathlib.Path(__file__).resolve().parent; T = pathlib.Path(os.environ.get('LEER_PB', pathlib.Path.home() / '.leer-pb')); what = sys.argv[1]; arm = what == 'arm'
out = T / 'build' / what; out.mkdir(parents=True, exist_ok=True); (T / 'tmp').mkdir(exist_ok=True)
FONTS = ['Inter-Regular', 'Inter-Italic', 'Inter-Medium', 'Inter-SemiBold', 'Inter-Bold', 'Literata-Regular', 'Literata-Medium', 'Literata-Bold', 'Literata-Italic', 'Literata-BoldItalic', 'Atkinson-Regular', 'Atkinson-Bold', 'Atkinson-Italic', 'Nunito-Regular', 'Nunito-Bold']
files = [(f + '.ttf', T / 'fonts' / (f + '.ttf')) for f in FONTS] + [(p.name, p) for p in sorted((T / 'icons').glob('*.svg'))] + [(p.name, p) for p in sorted((T / 'guiones').glob('*.pat'))] + [('cacert.pem', T / 'cacert.pem'), ('nombre.svg', here.parent / 'ios/Leer/Assets.xcassets/Nombre.imageset/nombre.svg')] + [(p.name, p) for p in sorted((T / 'fonts/reserva').glob('*.[ot]tf'))]
assert len(list((T / 'fonts/reserva').glob('*.[ot]tf'))) == 9, 'faltan letras de reserva (ver README)'
import json
for p in sorted((here.parent / 'ios/Leer/Idiomas').glob('*.json')):
    d = json.loads(p.read_text()); own = here / 'res' / p.name
    if own.exists(): d.update(json.loads(own.read_text()))
    q = out / p.name; q.write_text(json.dumps(d, ensure_ascii=False)); files.append((p.name, q))
s = '.section .rodata\n'; c = '#include "base.h"\n#include <cstring>\nextern "C" {\n'; t = ''
for i, (n, p) in enumerate(files): s += f'.balign 8\n.global a{i}\na{i}:\n.incbin "{p}"\n.byte 0\n.global b{i}\nb{i}:\n'; c += f'extern const unsigned char a{i}[], b{i}[];\n'; t += f'{{"{n}", a{i}, b{i}}},\n'
(out / 'datos.S').write_text(s + '.section .note.GNU-stack,"",%progbits\n'); (out / 'datos.cpp').write_text(c + '}\nstatic const struct { const char* n; const unsigned char *a, *b; } all[] = {\n' + t + '};\nAsset asset(const string& n) { for (auto& x : all) if (n == x.n) return {x.a, size_t(x.b - x.a - 1)}; return {nullptr, 0}; }\n')
mu = T / 'src' / ('mupdf-arm' if arm else 'mupdf-1.26.10-source'); lib = T / ('out-arm' if arm else 'out-host')
cxx = [str(T / 'bin/arm-c++')] if arm else ['g++']; cc = [str(T / 'bin/arm-cc')] if arm else ['gcc']
flags = ['-std=c++17', '-O1' if '--vigila' in sys.argv else '-O2', '-g0' if arm else '-g', '-Wall', '-Wno-misleading-indentation', '-Wno-unused-function', f'-I{T}/inc', f'-I{here}/src', f'-I{mu}/include', f'-I{mu}/thirdparty/freetype/include', f'-I{lib}/include', '-DCURL_STATICLIB', '-ffunction-sections', '-fdata-sections'] + ([] if arm else ['-fsanitize=address,undefined', '-fno-sanitize-recover=undefined'] if '--vigila' in sys.argv else [])
src = [p for p in sorted((here / 'src').glob('*.cpp')) if p.name != ('sim.cpp' if arm else 'pocketbook.cpp')] + [out / 'datos.cpp']
heads = max(p.stat().st_mtime for p in list((here / 'src').glob('*.h')) + [here / 'construye.py'])
# The headers are most of the work: here they are read once.
if not arm:
    pre = out / ('pre.v' if '--vigila' in sys.argv else 'pre'); pre.mkdir(exist_ok=True); g = pre / 'model.h.gch'
    if not g.exists() or g.stat().st_mtime < heads: subprocess.run(cxx + flags + ['-x', 'c++-header', str(here / 'src/screens.h'), '-o', str(pre / 'pre.h.gch')], check=True); (pre / 'pre.h').write_text('#include "screens.h"\n'); g.write_text('')
    flags += ['-include', str(pre / 'pre.h')]
def one(p):
    o = out / (p.stem + ('.v' if '--vigila' in sys.argv else '') + '.o')
    if o.exists() and o.stat().st_mtime > max(p.stat().st_mtime, heads): return o, None
    r = subprocess.run(cxx + flags + ['-c', str(p), '-o', str(o)], capture_output=True, text=True); return o, (r.stdout + r.stderr, r.returncode)
bad = False; objs = []
with cf.ThreadPoolExecutor(10) as ex:
    for o, r in ex.map(one, src):
        objs.append(str(o))
        if r and (r[0].strip() or r[1]): print(r[0][:3500]); bad |= r[1] != 0
if bad: sys.exit(1)
subprocess.run(cc + ['-c', str(out / 'datos.S'), '-o', str(out / 'datos.S.o')], check=True)
L = [f'{lib}/lib/lib{n}.a' for n in ('curl', 'mbedtls', 'mbedx509', 'mbedcrypto', 'everest', 'p256m')]
to = out / ('Ratona.app' if arm else 'leer-sim' + ('-vigila' if '--vigila' in sys.argv else ''))
r = subprocess.run(cxx + flags + objs + [str(out / 'datos.S.o'), f'{mu}/build/release/libmupdf.a', f'{mu}/build/release/libmupdf-third.a'] + L + ['-Wl,--gc-sections', '-ldl', '-lpthread', '-lm', '-o', str(to)] + (['-s'] if arm else ['-lz']), capture_output=True, text=True)
print((r.stdout + r.stderr)[:4000]); print(to, to.stat().st_size if r.returncode == 0 else 'no'); sys.exit(r.returncode)
