import LeerCore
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
            Section(tr("Al leer")) {
                Explained(icon: "hand.tap", title: tr("Toca un lado"), text: tr("Pasa la página. A la derecha avanza y a la izquierda vuelve. También puedes deslizar."))
                Explained(icon: "slider.horizontal.3", title: tr("Toca el centro"), text: tr("Muestra los controles: índice, búsqueda, marcador y ajustes. Tocar dos veces en cualquier sitio hace lo mismo."))
                Explained(icon: "highlighter", title: tr("Mantén el dedo sobre una palabra"), text: tr("Para subrayar, anotar, copiar o buscar lo que has elegido."))
                Explained(icon: "paintbrush", title: tr("Toca un subrayado"), text: tr("Cambia su color y su estilo, añade una nota o bórralo."))
                Explained(icon: "arrow.uturn.backward", title: tr("Vuelve de un salto"), text: tr("Al ir a otra parte del libro, un aviso al pie te deja volver a donde estabas."))
                Explained(icon: "textformat.size", title: tr("Ajusta la página"), text: tr("En los ajustes de lectura están la letra, los colores, los márgenes y cómo se pasa la página."))
            }
            Section(tr("Con los libros")) {
                Explained(icon: "book.closed", title: tr("Mantén el dedo sobre una portada"), text: tr("Para descargar el libro, guardarlo en Quiero leer, ponerlo en una lista o marcarlo como terminado."))
                Explained(icon: "checkmark.circle", title: tr("Elige varios a la vez"), text: tr("En el menú de la Biblioteca, «Elegir varios»."))
                Explained(icon: "arrow.down.circle", title: tr("Descarga lo que quieras leer sin conexión"), text: tr("Sin internet, la Biblioteca enseña y busca entre lo descargado."))
                Explained(icon: "app", title: tr("Mantén el dedo sobre el icono de la app"), text: tr("Para seguir con el último libro o buscar otro."))
            }
        }
        .navigationTitle(tr("Cómo se usa")).navigationBarTitleDisplayMode(.inline)
    }
}

struct NewsView: View {
    var body: some View {
        List {
            Section(tr("Lo último")) {
                Explained(icon: "pencil.tip", title: "Apple Pencil", text: tr("En un PDF, escribe sobre la página. En los demás libros, pasa el lápiz sobre el texto para subrayarlo."))
                Explained(icon: "rectangle.on.rectangle.angled", title: tr("Duelo de libros"), text: tr("En Descubrir: elige entre dos portadas hasta quedarte con tu próxima lectura."))
                Explained(icon: "arrow.up.right", title: tr("Cómo cambian tus gustos"), text: tr("En tu perfil de lector, que ahora también puedes compartir como imagen."))
                Explained(icon: "globe", title: tr("Varios idiomas"), text: tr("La app sigue el idioma del dispositivo, o el que elijas en Tu cuenta."))
                Explained(icon: "qrcode", title: tr("Entrar con un código"), text: tr("Vincula otro dispositivo sin escribir la contraseña: en Tu cuenta, «Vincular otro dispositivo»."))
                Explained(icon: "text.badge.plus", title: tr("Pedir un libro"), text: tr("Si falta un libro o una serie, pídelo desde la Biblioteca. Te avisaremos cuando llegue."))
                Explained(icon: "bell", title: tr("Avisos"), text: tr("Libros nuevos de tus autores y series, lo que te recomienden y lo que pediste."))
                Explained(icon: "text.bubble", title: tr("Reseñas y recomendaciones"), text: tr("Comparte tu opinión con los demás lectores de tu servidor, o recomienda un libro a alguien desde su ficha."))
                Explained(icon: "hand.thumbsup", title: tr("Me gusta y no me gusta"), text: tr("En la ficha de cada libro. Las sugerencias lo tienen en cuenta."))
                Explained(icon: "rectangle.stack", title: tr("Descubrir"), text: tr("Libros de uno en uno, con su resumen. Desliza a la derecha los que te interesen y a la izquierda los que no."))
                Explained(icon: "slider.horizontal.3", title: tr("Tus gustos"), text: tr("Unas preguntas para acertar más. Puedes cambiarlas en Descubrir."))
                Explained(icon: "square.grid.2x2", title: tr("Géneros ordenados"), text: tr("Las carpetas de la biblioteca, juntas por género."))
                Explained(icon: "waveform", title: tr("Mejor voz"), text: tr("Leer en voz alta elige sola la mejor voz que tengas, y te explica cómo bajar otras gratis."))
                Explained(icon: "person.text.rectangle", title: tr("Tu perfil de lector"), text: tr("En Recap: tus géneros y autores preferidos, libros elegidos para ti y otros para cambiar."))
                Explained(icon: "books.vertical", title: tr("Parecidos a este"), text: tr("En cada ficha, otros libros de tu biblioteca del mismo estilo y de otros autores."))
                Explained(icon: "calendar.badge.clock", title: tr("Cuándo lo acabarás"), text: tr("Con lo que lees al día, la fecha en que terminarás el libro."))
                Explained(icon: "quote.opening", title: tr("Una frase que subrayaste"), text: tr("Cada día una, en la pantalla de inicio. Se puede compartir como imagen."))
                Explained(icon: "globe", title: tr("Valoraciones y resúmenes"), text: tr("La nota de otros lectores, el resumen y quién es el autor, de Apple Books, Open Library y Wikipedia. Se quita en Tu cuenta."))
                Explained(icon: "text.badge.plus", title: tr("Tus listas"), text: tr("Agrupa libros a tu manera. Están en el menú de la Biblioteca."))
                Explained(icon: "star", title: tr("Estrellas y opinión"), text: tr("Al terminar un libro puedes puntuarlo y escribir qué te pareció. En «Terminados», ve primero los mejor valorados."))
                Explained(icon: "calendar", title: tr("Tu año en libros"), text: tr("En Recap: un reto para el año, lo terminado mes a mes y una imagen para compartir."))
                Explained(icon: "rosette", title: tr("Logros"), text: tr("También en Recap, para mirarlos cuando quieras."))
                Explained(icon: "character.book.closed", title: tr("Tus palabras"), text: tr("Las que guardas al leer, con su frase, para repasarlas. Están junto a tus subrayados."))
                Explained(icon: "arrow.down.doc", title: tr("Copia de seguridad"), text: tr("Guarda en un archivo lo que es solo tuyo, y recupéralo."))
                Explained(icon: "mic", title: tr("Siri y Atajos"), text: tr("Di «Continuar leyendo en Leer». Los libros descargados salen también en la búsqueda del dispositivo."))
                Explained(icon: "square.on.square", title: tr("Copias juntas"), text: tr("Un mismo título repetido ocupa un solo sitio, y en su ficha eliges la copia."))
            }
            Section(tr("Hace poco")) {
                Explained(icon: "bookmark", title: tr("Quiero leer"), text: tr("Guarda los libros que te llamen la atención."))
                Explained(icon: "square.stack", title: tr("Series completas"), text: tr("Su orden, lo que llevas leído y descargarlas de una vez."))
                Explained(icon: "paintpalette", title: tr("Más aspectos"), text: tr("Medianoche, Cartel y Periódico, un color de acento propio y otros iconos."))
                Explained(icon: "bell", title: tr("Recordatorio diario"), text: tr("Se activa en Tu cuenta."))
            }
        }
        .navigationTitle(tr("Novedades")).navigationBarTitleDisplayMode(.inline)
    }
}
