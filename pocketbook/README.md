# Ratona para PocketBook

La misma app que la del iPhone, hecha para la tinta electrónica: mismo diseño, mismos textos y mismos idiomas. Está pensada para el PocketBook Era (1264 × 1680) y se adapta a otros tamaños.

## Instalar

1. Conecta el PocketBook al ordenador por USB.
2. Copia `Ratona.app` en la carpeta `applications`. Si tenías `Leer.app` o `Solapa.app`, bórralas: es la misma app con sus nombres de antes, y lo tuyo se conserva.
3. Desconéctalo. La app sale en el menú de aplicaciones.
4. Escribe la dirección de tu servidor y entra con tu usuario o con un código.

Los libros y ajustes quedan en `applications/leer-datos`. Si algo falla, lo que pasó está en `applications/leer-datos/registro.txt`.

## Lo que no hace

Leer en voz alta, Apple Pencil, animaciones (salvo la de entrada), colores y temas, desplazamiento continuo, avisos con la app cerrada y subrayados nuevos en un PDF. Completar datos con internet y juntar libros repetidos se hace en el panel web.

## Compilar

`LEER_PB` (por defecto `~/.leer-pb`) guarda las herramientas: zig 0.14.1 en `zig/` con sus envoltorios en `bin/`, MuPDF 1.26.10 con `mupdf.patch` aplicado, curl con mbedTLS en `out-arm/` y `out-host/`, las letras en `fonts/` (las de `fonts/reserva/`, Noto y Droid, libres y sacadas de MuPDF, ponen lo que no tienen las demás: griego antiguo, hebreo, árabe, chino, japonés, coreano, signos y emojis), los iconos en `icons/` y los patrones de guiones en `guiones/`.

    ./motor.sh                    # MuPDF, después de aplicar o cambiar mupdf.patch
    ./construye.py arm            # Ratona.app
    ./construye.py sim --vigila   # la app para este ordenador, vigilando la memoria
    ./textos.py                   # que no falte ningún texto en ningún idioma
    ./prueba.py http://127.0.0.1:8199 fotos   # todo el recorrido contra un servidor de prueba
    emulado/corre.sh casa < guion # el archivo del aparato, en un emulador

## Licencias

Este programa enlaza MuPDF, así que lo de esta carpeta se publica con la licencia GNU AGPL 3 (https://www.gnu.org/licenses/agpl-3.0.html). Lleva además:

- MuPDF, de Artifex Software: AGPL 3. El cambio que se le hace está en `mupdf.patch`.
- curl (licencia de curl), mbedTLS (Apache 2.0), JSON for Modern C++ (MIT).
- Letras Literata, Inter, Nunito y Atkinson Hyperlegible: SIL Open Font License 1.1.
- Iconos Lucide: ISC.
- Patrones de guiones de hyph-utf8: MIT, BSD, LPPL y otras, según el idioma; cada una está en su archivo de origen.

El simulador también sabe tocar al azar, para buscar cierres: `echo "mono 7 900" | leer-sim-vigila` (semilla y número de toques). `LEER_PANTALLA=1072x1448` prueba otro tamaño de pantalla.
