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
        PageList {
            Section(tr("Al leer")) {
                Explained(icon: "hand.tap", title: tr("Toca un lado"), text: tr("Pasa la página. A la derecha avanza y a la izquierda vuelve. También puedes deslizar."))
                Explained(icon: "slider.horizontal.3", title: tr("Toca el centro"), text: tr("Muestra los controles: índice, búsqueda, marcador y ajustes. Tocar dos veces en cualquier sitio hace lo mismo."))
                Explained(icon: "highlighter", title: tr("Mantén el dedo sobre una palabra"), text: tr("Para subrayar, anotar, copiar o buscar lo que has elegido."))
                Explained(icon: "paintbrush", title: tr("Toca un subrayado"), text: tr("Cambia su color y su estilo, añade una nota o bórralo."))
                Explained(icon: "arrow.uturn.backward", title: tr("Vuelve de un salto"), text: tr("Al ir a otra parte del libro, un aviso al pie te deja volver a donde estabas."))
                Explained(icon: "text.book.closed", title: tr("Toca el título del libro"), text: tr("Con los controles a la vista: repasar por dónde ibas, traducir la página o ir a una página o a un porcentaje."))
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
        PageList {
            Section(tr("Lo último")) {
                Explained(icon: "person.2", title: tr("Quién es quién"), text: tr("En el menú del libro, los personajes y lugares que han salido hasta tu página, sin destriparte nada."))
                Explained(icon: "calendar", title: tr("Terminar para un día"), text: tr("Pon una fecha en la ficha del libro y te dirá hasta dónde leer hoy."))
                Explained(icon: "book.closed", title: "PocketBook", text: tr("La misma biblioteca, también en un lector de tinta: tus libros, tu progreso y tus subrayados."))
                Explained(icon: "text.book.closed", title: tr("Papel electrónico"), text: tr("En Aspecto de la app o en los ajustes de lectura: la pantalla en blanco y negro, como un lector de tinta."))
                Explained(icon: "square.stack.3d.down.right", title: tr("Series incompletas"), text: tr("En Pedir un libro: los tomos que faltan de cada serie, para pedirlos con un toque."))
                Explained(icon: "text.redaction", title: tr("Repasar por dónde ibas"), text: tr("Al leer, en el menú del título: lo último que leíste, para retomar el hilo."))
                Explained(icon: "character.bubble", title: tr("Traducir la página"), text: tr("En el mismo menú, para los libros en otro idioma."))
                Explained(icon: "arrow.right.to.line", title: tr("Ir a una página"), text: tr("O a un porcentaje del libro, también en el menú del título."))
                Explained(icon: "arrow.uturn.backward", title: tr("Deshacer un subrayado borrado"), text: tr("Al quitarlo, un aviso te deja recuperarlo."))
                Explained(icon: "square.stack.3d.up", title: tr("Sigue tus series"), text: tr("En la pantalla de inicio, el siguiente libro de cada serie que has empezado."))
                Explained(icon: "wand.and.stars", title: tr("Listas que se hacen solas"), text: tr("Tú pones las condiciones y los libros entran por su cuenta."))
                Explained(icon: "laptopcomputer.and.iphone", title: tr("Dispositivos con tu cuenta"), text: tr("En Tu cuenta: dónde tienes la sesión abierta, y cerrarla donde quieras."))
                Explained(icon: "stethoscope", title: tr("Diagnóstico"), text: tr("Si algo falla, en Tu cuenta: mira qué pasa y cópialo para quien te ayude."))
                Explained(icon: "arrow.down.circle", title: tr("Descargas que continúan"), text: tr("Si se corta la conexión, una descarga sigue por donde iba."))
            }
            Section(tr("Hace poco")) {
                Explained(icon: "pencil.tip", title: "Apple Pencil", text: tr("En un PDF, escribe sobre la página. En los demás libros, pasa el lápiz sobre el texto para subrayarlo."))
                Explained(icon: "rectangle.on.rectangle.angled", title: tr("Duelo de libros"), text: tr("En Descubrir: elige entre dos portadas hasta quedarte con tu próxima lectura."))
                Explained(icon: "globe", title: tr("Varios idiomas"), text: tr("La app sigue el idioma del dispositivo, o el que elijas en Tu cuenta."))
                Explained(icon: "qrcode", title: tr("Entrar con un código"), text: tr("Vincula otro dispositivo sin escribir la contraseña: en Tu cuenta, «Vincular otro dispositivo»."))
                Explained(icon: "text.badge.plus", title: tr("Pedir un libro"), text: tr("Si falta un libro o una serie, pídelo desde la Biblioteca. Te avisaremos cuando llegue."))
                Explained(icon: "bell", title: tr("Avisos"), text: tr("Libros nuevos de tus autores y series, lo que te recomienden y lo que pediste."))
                Explained(icon: "text.bubble", title: tr("Reseñas y recomendaciones"), text: tr("Comparte tu opinión con los demás lectores de tu servidor, o recomienda un libro a alguien desde su ficha."))
                Explained(icon: "rectangle.stack", title: tr("Descubrir"), text: tr("Libros de uno en uno, con su resumen. Desliza a la derecha los que te interesen y a la izquierda los que no."))
                Explained(icon: "person.text.rectangle", title: tr("Tu perfil de lector"), text: tr("En Recap: tus géneros y autores preferidos, libros elegidos para ti y otros para cambiar."))
                Explained(icon: "calendar.badge.clock", title: tr("Cuándo lo acabarás"), text: tr("Con lo que lees al día, la fecha en que terminarás el libro."))
            }
        }
        .navigationTitle(tr("Novedades")).navigationBarTitleDisplayMode(.inline)
    }
}
