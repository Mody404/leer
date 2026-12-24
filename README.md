# Solapa

Antes se llamaba Leer; las carpetas y el repositorio conservan ese nombre.

App para leer tu propia biblioteca de **epub y PDF** en iPhone, iPad y Android, con un servidor tuyo.

- Cada persona con su usuario; el progreso se guarda y pasa de un dispositivo a otro.
- Descarga de libros para leer sin conexión.
- Subrayados de colores con notas, marcadores, búsqueda, notas al pie en una ventana, imágenes a pantalla completa.
- Lectura en voz alta con temporizador.
- Letra, tamaño, grosor, márgenes, temas claro, sepia y oscuros, y brillo.
- PDF con índice, búsqueda, zoom con los dedos y colores de noche.
- Un resumen de lo que has leído.
- Sin anuncios ni servicios de terceros: la app solo habla con el servidor que tú le digas.

## La app

En iPhone, iPad y Android se instala y, al entrar, pide **la dirección de tu servidor**, tu usuario y tu contraseña.

**iPhone y iPad (iOS 16.4 o posterior).** Es una app nativa en SwiftUI (carpeta `ios/`). En *Actions → iOS nativa → Run workflow* GitHub compila `Leer.ipa`, sin firmar.
Se instala con [Sideloadly](https://sideloadly.io) o [AltStore](https://altstore.io) y cualquier Apple ID; con uno gratuito hay que renovarla cada 7 días.

**Android.** `deploy/build-apk.sh` crea `app/leer.apk` (necesita Java 21 y el SDK de Android). Exige que el servidor use https.

## El servidor

Los libros van en carpetas, una por libro, dentro de carpetas de categoría. La portada y `metadata.json` (el formato de Audiobookshelf) son opcionales:

```
books/
  Novela/
    El faro/
      El faro.epub
      cover.jpg
      metadata.json
```

Hace falta Docker:

```bash
git clone https://github.com/Mody404/leer /opt/leer/src && cd /opt/leer/src
cp deploy/compose.leer.yaml /opt/leer/compose.yaml      # pon la carpeta de tus libros
mkdir -p /opt/leer/data/public && chown -R 1000:1000 /opt/leer/data
cd /opt/leer && docker compose up -d --build
docker compose exec -e LEER_ADMIN_PASS='una-contraseña-larga' leer node dist/cli.js create-admin admin
docker compose exec leer node dist/cli.js scan
```

Pon delante un proxy con https (`deploy/Caddyfile.leer` es un ejemplo). Los demás usuarios se crean desde *Tu cuenta → Administración*.
La carpeta de libros se monta en solo lectura: Solapa nunca la modifica.

### El panel web

En `https://tu-servidor/leer/panel/` se administra todo desde un navegador: libros (editar, cambiar varios a la vez, subir arrastrando), peticiones, avisos, reseñas, usuarios, registro y copias de seguridad. Entran solo las cuentas de administrador. Para leer está la app.

También completa sola las portadas, los resúmenes y los años que faltan (los busca en Apple Books y Open Library enviando solo el título y el autor, y no cambia nada hasta que lo apruebas), usa el resumen que muchos epub llevan dentro, junta los libros repetidos y dice qué tomos faltan en cada serie.

## Desarrollo

```bash
cd server && npm ci && npm test
cd app && npm ci && npm test && npm run dev
```

En iPhone y iPad, los epub se leen con [Readium](https://github.com/readium/swift-toolkit) (BSD) y los PDF con el lector de Apple. En Android, el lector de epub es [foliate-js](https://github.com/johnfactotum/foliate-js) (MIT) con cambios propios, y el de PDF, [PDF.js](https://github.com/mozilla/pdf.js) (Apache 2.0).
