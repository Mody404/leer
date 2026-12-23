import LeerCore
import SwiftUI

/// In the menu of a book, or of several: into which lists they go.
struct ListMenu: View {
    let books: [Book]
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Menu {
            Section {
                ForEach(model.lists) { l in
                    let inside = holds(l)
                    Button { model.put(books, in: l, !inside) } label: { if inside { Label(l.name, systemImage: "checkmark") } else { Text(l.name) } }
                }
            }
            Section { Button { model.newListWith = books } label: { Label(tr("Lista nueva…"), systemImage: "plus") } }
        } label: { Label(tr("Añadir a una lista"), systemImage: "text.badge.plus") }
        .disabled(books.isEmpty)
    }
    private func holds(_ l: BookList) -> Bool { !books.isEmpty && books.allSatisfy { b in l.books.contains { $0.id == b.id } } }
}

/// The person's own lists.
struct ListsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var deleting: BookList?

    var body: some View {
        PageList {
            Section {
                if model.thumbs.values.contains(true) { NavigationLink(value: Room.liked) { made(tr("Me gusta"), tr("Los que marcaste con el pulgar arriba"), "hand.thumbsup") } }
                ForEach(AutoList.allCases, id: \.self) { l in NavigationLink(value: Room.auto(l)) { made(l.name, l.text, l.icon) } }
            } header: { Text(tr("Se hacen solas")) }
            Section {
                if model.lists.isEmpty { none.listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
                ForEach(model.lists) { l in
                    NavigationLink(value: Room.list(l.id)) { row(l) }
                        .swipeActions { Button(tr("Borrar"), role: .destructive) { deleting = l } }
                }
            } header: { if !model.lists.isEmpty { Text(tr("Las tuyas")) } } footer: { if !model.lists.isEmpty { Text(tr("Tus listas están en todos tus dispositivos.")) } }
        }
        .navigationTitle(tr("Mis listas"))
        .toolbar { Button { model.newListWith = [] } label: { Image(systemName: "plus") }.accessibilityLabel(tr("Lista nueva")) }
        .confirmationDialog(tr("¿Borrar la lista «\(deleting?.name ?? "")»?"), isPresented: Binding<Bool>(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { l in
            Button(tr("Borrar la lista"), role: .destructive) { model.deleteList(l.id) }
        } message: { _ in Text(tr("Los libros siguen en la biblioteca.")) }
    }

    private var none: some View {
        Blank(icon: "text.badge.plus", title: tr("Aún no tienes listas"), text: tr("Para agrupar libros a tu manera: los del verano, los del club de lectura… Las tendrás en todos tus dispositivos.")) {
            Button(tr("Crear una lista")) { model.newListWith = [] }.buttonStyle(Filled(secondary: true)).padding(.top, 6)
        }
    }
    private func made(_ name: String, _ text: String, _ icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).foregroundStyle(Color.leaf).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.callout.weight(.medium)).foregroundStyle(Color.ink)
                Text(text).font(.footnote).foregroundStyle(Color.quiet)
            }
        }
        .frame(minHeight: 48)
    }
    private func row(_ l: BookList) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: -26) { ForEach(l.books.prefix(3)) { b in Cover(book: b, width: 38) } }.frame(width: 64, alignment: .leading).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(l.name).font(.callout.weight(.medium)).foregroundStyle(Color.ink)
                Text(l.books.count == 1 ? tr("1 libro") : tr("\(l.books.count) libros")).font(.footnote).foregroundStyle(Color.quiet)
            }
        }
        .padding(.vertical, 4).frame(minHeight: 62)
    }
}

/// The books with a thumb up.
struct LikedView: View {
    @EnvironmentObject private var model: AppModel
    @State private var books: [Book] = []
    @State private var ready = false
    var body: some View {
        List { ForEach(books) { b in NavigationLink(value: b) { BookLine(book: b, detail: b.standingText) }.bookMenu(b).listRowBackground(Color.surface) } }
            .scrollContentBackground(.hidden).background(Color.page)
            .overlay { if ready, books.isEmpty { Blank(icon: "hand.thumbsup", title: tr("Aún no hay nada aquí"), text: tr("Toca «Me gusta» en la ficha de un libro.")) } }
            .navigationTitle(tr("Me gusta"))
            .task(id: model.changes) { books = await model.withProgress(await model.store?.tastes().liked ?? []); ready = true }
    }
}

extension Book {
    /// How far along it is, in words; nothing when it has not been begun.
    var standingText: String { finished == true ? tr("Leído") : (progress ?? 0) > 0 ? tr("Leído: \(Format.percent(progress ?? 0))") : "" }
}

struct ListView: View {
    let id: String
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var deleting = false
    @State private var name = ""

    private var list: BookList? { model.lists.first { $0.id == id } }
    /// With how far each has been read by now, and not when it was put here.
    @State private var standing: [Book] = []
    private var books: [Book] {
        let now = Dictionary(standing.map { ($0.id, $0) }) { $1 }
        return (list?.books ?? []).map { now[$0.id] ?? $0 }
    }
    private var count: String { books.count == 1 ? tr("1 libro") : tr("\(books.count) libros") }

    var body: some View {
        List {
            Section {
                ForEach(books) { b in
                    NavigationLink(value: b) { BookLine(book: b, detail: b.standingText) }.bookMenu(b).listRowBackground(Color.surface)
                        .swipeActions { Button(tr("Quitar"), role: .destructive) { if let list { model.put([b], in: list, false) } } }
                }
            } header: { if !books.isEmpty { Text(count).textCase(nil) } }
        }
        .scrollContentBackground(.hidden).background(Color.page)
        .overlay {
            // Erased on another device, with this one looking at it.
            if list == nil { Blank(icon: "text.badge.xmark", title: tr("Esta lista ya no existe"), text: tr("Se ha borrado, aquí o en otro de tus dispositivos.")) }
            else if books.isEmpty { Blank(icon: "books.vertical", title: tr("Esta lista está vacía"), text: tr("Mantén el dedo sobre una portada y elige «Añadir a una lista».")) }
        }
        .navigationTitle(list?.name ?? tr("Lista"))
        .toolbar {
            if list != nil {
                Menu {
                    Button { name = list?.name ?? ""; renaming = true } label: { Label(tr("Cambiar el nombre"), systemImage: "pencil") }
                    if !books.isEmpty { Button { model.keepSeries(books, name: list?.name ?? "", done: tr("Descargados")) } label: { Label(tr("Descargar todos"), systemImage: "arrow.down.circle") } }
                    MenuErase(text: tr("Borrar la lista")) { deleting = true }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(tr("Más opciones"))
            }
        }
        .task(id: "\(model.changes)-\(list?.books.count ?? 0)") { standing = await model.withProgress(list?.books ?? []) }
        .alert(tr("Nombre de la lista"), isPresented: $renaming) {
            TextField(tr("Nombre"), text: $name)
            Button(tr("Guardar")) { model.renameList(id, name) }
            Button(tr("Cancelar"), role: .cancel) {}
        }
        .confirmationDialog(tr("¿Borrar la lista?"), isPresented: $deleting, titleVisibility: .visible) {
            Button(tr("Borrar la lista"), role: .destructive) { dismiss(); model.deleteList(id) }
        } message: { Text(tr("Los libros siguen en la biblioteca.")) }
    }
}

// MARK: Holding a cover

/// What can be done with a book by holding its cover, with the cover itself and a few words about it on top.
/// The entries are a view of their own: they are only worked out, and only listen to the downloads, while the menu is open.
struct BookActions: ViewModifier {
    let book: Book
    var notForMe: (() -> Void)?
    func body(content: Content) -> some View {
        content.contextMenu { BookActionList(book: book, notForMe: notForMe) } preview: { BookPreview(book: book) }
    }
}

/// First what is done most, then where it is kept, then what one thinks of it. What takes away goes last.
private struct BookActionList: View {
    let book: Book
    let notForMe: (() -> Void)?
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var downloads: Downloads
    private var has: Bool { downloads.has(book.id) }

    var body: some View {
        Section {
            Button { model.read(book) } label: { Label((book.progress ?? 0) > 0 && book.finished != true ? tr("Continuar") : tr("Leer"), systemImage: "book") }
            if !has { download }
            wish
            ListMenu(books: [book])
        }
        Section {
            Button { Task { await model.mark(book, done: book.finished != true) } } label: {
                Label(book.finished == true ? tr("Marcar como no leído") : tr("Marcar como terminado"), systemImage: book.finished == true ? "arrow.uturn.backward" : "checkmark")
            }
            Menu { ThumbMenu(book: book) } label: { Label(tr("Qué te parece"), systemImage: "hand.thumbsup") }
            Button { model.recommending = book } label: { Label(tr("Recomendar a alguien"), systemImage: "paperplane") }
            Button { model.reporting = book } label: { Label(tr("Avisar de un problema"), systemImage: "exclamationmark.bubble") }
        }
        if has || notForMe != nil {
            Section {
                if let notForMe { Button(action: notForMe) { Label(tr("No me interesa"), systemImage: "eye.slash") } }
                if has { Button(role: .destructive) { downloads.remove(book.id) } label: { Label(tr("Quitar descarga"), systemImage: "trash") } }
            }
        }
    }
    @ViewBuilder private var wish: some View {
        if model.isWished(book.id) {
            Button { model.wish(book, false) } label: { Label(tr("Quitar de Quiero leer"), systemImage: "bookmark.slash") }
        } else if book.finished != true {
            Button { model.wish(book, true) } label: { Label(tr("Quiero leer"), systemImage: "bookmark") }
        }
    }
    @ViewBuilder private var download: some View {
        if downloads.going.contains(book.id) {
            Button { downloads.cancel(book.id) } label: { Label(tr("Cancelar descarga"), systemImage: "xmark") }
        } else {
            Button { model.keep(book) } label: { Label(tr("Descargar"), systemImage: "arrow.down.circle") }
        }
    }
}

/// What rises over the page while the menu is open.
private struct BookPreview: View {
    let book: Book
    private var place: String { [book.series, book.category.isEmpty ? nil : book.category].compactMap { $0 }.joined(separator: ", ") }
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Cover(book: book, width: 92)
            VStack(alignment: .leading, spacing: 5) {
                Text(book.title).font(.title(.headline)).foregroundStyle(Color.ink).lineLimit(4)
                if !book.authors.isEmpty { Text(book.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Color.quiet).lineLimit(2) }
                if !place.isEmpty { Text(place).font(.footnote).foregroundStyle(Color.quiet).lineLimit(2) }
                Spacer(minLength: 0)
                ReadState(book: book)
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18).frame(width: 310).fixedSize(horizontal: false, vertical: true).background(Color.page)
    }
}
