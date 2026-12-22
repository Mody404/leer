# Código de terceros

`foliate-js/`: copia de https://github.com/johnfactotum/foliate-js
en el commit `78914aef4466eb960965702401634c2cb348e9b1` (licencia MIT, ver `foliate-js/LICENSE`).
Solo los módulos que usa el lector epub. `pdf.js` es un sustituto vacío propio:
los PDF los dibuja `src/reader/PdfReader.tsx` con `pdfjs-dist`.

## Cambios propios en `foliate-js/paginator.js`

Marcados en el código con `LEER:`. En pantallas táctiles un toque llega al motor dos veces
(como toque para pasar página y como fin de gesto que «ajusta» la página). En el cambio de
capítulo las dos órdenes cargaban el capítulo siguiente a la vez; una carga quedaba esperando
para siempre y el lector dejaba de pasar páginas.

- `snap()` no hace nada si ya hay un paso de página en curso, y bloquea mientras cambia de capítulo.
- `snap()` vuelve de la página en blanco del borde cuando no hay capítulo en esa dirección.
- `#turnPage()` libera siempre el bloqueo (`try/finally`).

- Mientras hay texto seleccionado, mover el dedo no pasa de página.
- Un capítulo ya descartado no intenta recolocarse (daba errores internos).
- Una diferencia de menos de un píxel no se anima (bloqueaba el toque que pasaba página), y la animación dura 220 ms.

Al actualizar foliate-js hay que volver a aplicar estos cambios.
