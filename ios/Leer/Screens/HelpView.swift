import SwiftUI

/// A page of short explanations, each with its picture.
private struct Explained: View {
    let icon: String, title: String, text: String
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title3).foregroundStyle(Color.leaf).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.medium))
                Text(text).font(.subheadline).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4).accessibilityElement(children: .combine)
    }
}

struct GesturesView: View {
    var body: some View {
        List {
            Section("Al leer") {
                Explained(icon: "hand.tap", title: "Toca un lado", text: "Pasa la página. A la derecha avanza y a la izquierda vuelve. También puedes deslizar.")
                Explained(icon: "slider.horizontal.3", title: "Toca el centro", text: "Muestra los controles: índice, búsqueda, marcador y ajustes. Tocar dos veces en cualquier sitio hace lo mismo.")
                Explained(icon: "highlighter", title: "Mantén el dedo sobre una palabra", text: "Para subrayar, anotar, copiar o buscar lo que has elegido.")
                Explained(icon: "paintbrush", title: "Toca un subrayado", text: "Cambia su color y su estilo, añade una nota o bórralo.")
                Explained(icon: "arrow.uturn.backward", title: "Vuelve de un salto", text: "Al ir a otra parte del libro, un aviso al pie te deja volver a donde estabas.")
                Explained(icon: "textformat.size", title: "Ajusta la página", text: "En los ajustes de lectura están la letra, los colores, los márgenes y cómo se pasa la página.")
            }
            Section("Con los libros") {
                Explained(icon: "book.closed", title: "Mantén el dedo sobre una portada", text: "Para descargar el libro, guardarlo en Quiero leer, ponerlo en una lista o marcarlo como terminado.")
                Explained(icon: "checkmark.circle", title: "Elige varios a la vez", text: "En el menú de la Biblioteca, «Elegir varios».")
                Explained(icon: "arrow.down.circle", title: "Descarga lo que quieras leer sin conexión", text: "Sin internet, la Biblioteca enseña y busca entre lo descargado.")
                Explained(icon: "app", title: "Mantén el dedo sobre el icono de la app", text: "Para seguir con el último libro o buscar otro.")
            }
        }
        .navigationTitle("Cómo se usa").navigationBarTitleDisplayMode(.inline)
    }
}

struct NewsView: View {
    var body: some View {
        List {
            Section("Lo último") {
                Explained(icon: "hand.thumbsup", title: "Me gusta y no me gusta", text: "En la ficha de cada libro. Las sugerencias lo tienen en cuenta.")
                Explained(icon: "rectangle.stack", title: "Descubrir", text: "Libros de uno en uno, con su resumen. Desliza a la derecha los que te interesen y a la izquierda los que no.")
                Explained(icon: "slider.horizontal.3", title: "Tus gustos", text: "Unas preguntas para acertar más. Puedes cambiarlas en Descubrir.")
                Explained(icon: "square.grid.2x2", title: "Géneros ordenados", text: "Las carpetas de la biblioteca, juntas por género.")
                Explained(icon: "waveform", title: "Mejor voz", text: "Leer en voz alta elige sola la mejor voz que tengas, y te explica cómo bajar otras gratis.")
                Explained(icon: "person.text.rectangle", title: "Tu perfil de lector", text: "En Recap: tus géneros y autores preferidos, libros elegidos para ti y otros para cambiar.")
                Explained(icon: "books.vertical", title: "Parecidos a este", text: "En cada ficha, otros libros de tu biblioteca del mismo estilo y de otros autores.")
                Explained(icon: "calendar.badge.clock", title: "Cuándo lo acabarás", text: "Con lo que lees al día, la fecha en que terminarás el libro.")
                Explained(icon: "quote.opening", title: "Una frase que subrayaste", text: "Cada día una, en la pantalla de inicio. Se puede compartir como imagen.")
                Explained(icon: "globe", title: "Valoraciones y resúmenes", text: "La nota de otros lectores, el resumen y quién es el autor, de Apple Books, Open Library y Wikipedia. Se quita en Tu cuenta.")
                Explained(icon: "text.badge.plus", title: "Tus listas", text: "Agrupa libros a tu manera. Están en el menú de la Biblioteca.")
                Explained(icon: "star", title: "Estrellas y opinión", text: "Al terminar un libro puedes puntuarlo y escribir qué te pareció. En «Terminados», ve primero los mejor valorados.")
                Explained(icon: "calendar", title: "Tu año en libros", text: "En Recap: un reto para el año, lo terminado mes a mes y una imagen para compartir.")
                Explained(icon: "rosette", title: "Logros", text: "También en Recap, para mirarlos cuando quieras.")
                Explained(icon: "character.book.closed", title: "Tus palabras", text: "Las que guardas al leer, con su frase, para repasarlas. Están junto a tus subrayados.")
                Explained(icon: "arrow.down.doc", title: "Copia de seguridad", text: "Guarda en un archivo lo que solo está en este dispositivo, y recupéralo.")
                Explained(icon: "mic", title: "Siri y Atajos", text: "Di «Continuar leyendo en Leer». Los libros descargados salen también en la búsqueda del dispositivo.")
                Explained(icon: "square.on.square", title: "Copias juntas", text: "Un mismo título repetido ocupa un solo sitio, y en su ficha eliges la copia.")
            }
            Section("Hace poco") {
                Explained(icon: "bookmark", title: "Quiero leer", text: "Guarda los libros que te llamen la atención.")
                Explained(icon: "square.stack", title: "Series completas", text: "Su orden, lo que llevas leído y descargarlas de una vez.")
                Explained(icon: "paintpalette", title: "Más aspectos", text: "Medianoche, Cartel y Periódico, un color de acento propio y otros iconos.")
                Explained(icon: "bell", title: "Recordatorio diario", text: "Se activa en Tu cuenta.")
            }
        }
        .navigationTitle("Novedades").navigationBarTitleDisplayMode(.inline)
    }
}
