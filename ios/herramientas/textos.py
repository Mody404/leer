"""The texts of the app that need a translation, as the files in Leer/Idiomas name them.
Run it from ios/: `python3 herramientas/textos.py` says what is missing or left over in each language, and fails if anything is."""
import glob, json, re, sys

# What the server may answer. It speaks Spanish; the app knows these.
SERVER = ["El archivo está incompleto o dañado", "Está protegido y no se puede abrir", "Le faltan los capítulos", "No es un epub válido: le falta el índice", "No tiene capítulos",
          "Datos no válidos", "Error del servidor", "Petición no válida"]


def literal(s, i):
    """The literal that starts at the quote i: its key and where it ends."""
    key, i = "", i + 1
    while s[i] != '"':
        if s.startswith("\\(", i):
            depth, i = 1, i + 2
            while depth:
                if s[i] == '"': i = literal(s, i)[1]; continue
                depth += {"(": 1, ")": -1}.get(s[i], 0); i += 1
            key += "{}"; continue
        if s[i] == "\\": key += {"n": "\n", "t": "\t"}.get(s[i + 1], s[i + 1]); i += 2; continue
        key += s[i]; i += 1
    return key, i + 1


def keys():
    out = {}
    for f in sorted(glob.glob("Leer/**/*.swift", recursive=True) + glob.glob("Core/Sources/**/*.swift", recursive=True)):
        s = open(f, encoding="utf-8").read()
        for m in re.finditer(r'\b(?:tr|Phrase)\("', s): out.setdefault(literal(s, m.end() - 1)[0], f)
    for f in glob.glob("../server/src/**/*.ts", recursive=True):
        if ".test." in f: continue
        s = open(f, encoding="utf-8").read()
        for m in re.finditer(r"HttpError\([^;'\n]*?'([^']+)'|BAD_CODE = '([^']+)'|LAST_ADMIN = '([^']+)'|BAD_LOGIN = '([^']+)'|class \w+ extends HttpError.*?'([^']+)'", s): out.setdefault(next(g for g in m.groups() if g), f)
        for m in re.finditer(r"ValidationError\('([^']+)'\)|ValidationError\(`([^`]+)`\)", s): out.setdefault(re.sub(r"\$\{[^}]*\}", "{}", m[1] or m[2]), f)
    for k in SERVER: out.setdefault(k, "server")
    return list(out)


if __name__ == "__main__":
    wanted, bad = keys(), False
    if "--lista" in sys.argv: print(json.dumps(wanted, ensure_ascii=False, indent=0)); sys.exit()
    for f in sorted(glob.glob("Leer/Idiomas/*.json")):
        have = json.load(open(f, encoding="utf-8"))
        for word, ks in (("falta", [k for k in wanted if k not in have]), ("sobra", [k for k in have if k not in wanted])):
            for k in ks: print(f, word, repr(k)); bad = True
    sys.exit(bad)
