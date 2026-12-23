import LeerCore
import SwiftUI

/// In the menu of a book, or of several: into which lists they go.
struct ListMenu: View {
    let books: [Book]
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Menu {
            ForEach(model.lists) { l in
                let inside = holds(l)
                Button { model.put(books, in: l, !inside) } label: { if inside { Label(l.name, systemImage: "checkmark") } else { Text(l.name) } }
            }
            Button { model.newListWith = books } label: { Label(tr("Lista nueva…"), systemImage: "plus") }
        } label: { Label(tr("Añadir a una lista"), systemImage: "text.badge.plus") }
        .disabled(books.isEmpty)
    }
    private func holds(_ l: BookList) -> Bool {
        let have = Set(l.books.map(\.id))
        return !books.isEmpty && books.allSatisfy { have.contains($0.id) }
    }
}

/// The person's own lists.
struct ListsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var deleting: BookList?

    var body: some View {
        List {
            if model.thumbs.values.contains(true) {
                Section { NavigationLink(value: Room.liked) { Label(tr("Me gusta"), systemImage: "hand.thumbsup.fill").foregroundStyle(Color.ink).frame(minHeight: 44) } }.listRowBackground(Color.surface)
            }
            Section {
                ForEach(model.lists) { l in
                    NavigationLink(value: Room.list(l.id)) { row(l) }
                        .swipeActions { Button(tr("Borrar"), role: .destructive) { deleting = l } }
                }
            } footer: { if !model.lists.isEmpty { Text(tr("Tus listas están en todos tus dispositivos.")) } }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden).background(Color.page)
        .overlay {
            if model.lists.isEmpty, !model.thumbs.values.contains(true) {
                Blank(icon: "text.badge.plus", title: tr("Aún no tienes listas"), text: tr("Para agrupar libros a tu manera: los del verano, los del club de lectura… Las tendrás en todos tus dispositivos.")) {
                    Button(tr("Crear una lista")) { model.newListWith = [] }.buttonStyle(Filled(secondary: true)).padding(.top, 6)
                }
            }
        }
        .navigationTitle(tr("Mis listas"))
        .toolbar { Button { model.newListWith = [] } label: { Image(systemName: "plus") }.accessibilityLabel(tr("Lista nueva")) }
        .confirmationDialog(tr("¿Borrar la lista «\(deleting?.name ?? "")»?"), isPresented: Binding<Bool>(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { l in
            Button(tr("Borrar la lista"), role: .destructive) { model.deleteList(l.id) }
        } message: { _ in Text(tr("Los libros siguen en la biblioteca.")) }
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
    var body: some View {
        List { ForEach(books) { b in NavigationLink(value: b) { BookLine(book: b) }.bookMenu(b).listRowBackground(Color.surface) } }
            .scrollContentBackground(.hidden).background(Color.page)
            .overlay { if books.isEmpty { Blank(icon: "hand.thumbsup", title: tr("Aún no hay nada aquí"), text: tr("Toca «Me gusta» en la ficha de un libro.")) } }
            .navigationTitle(tr("Me gusta"))
            .task(id: model.changes) { books = await model.withProgress(await model.store?.tastes().liked ?? []) }
    }
}

struct ListView: View {
    let id: String
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var deleting = false
    @State private var name = ""

    private var list: BookList? { model.lists.first { $0.id == id } }

    var body: some View {
        List {
            ForEach(list?.books ?? []) { b in
                NavigationLink(value: b) { BookLine(book: b) }.bookMenu(b).listRowBackground(Color.surface)
                    .swipeActions { Button(tr("Quitar"), role: .destructive) { if let list { model.put([b], in: list, false) } } }
            }
        }
        .scrollContentBackground(.hidden).background(Color.page)
        .overlay {
            if list?.books.isEmpty ?? true { Blank(icon: "books.vertical", title: tr("Esta lista está vacía"), text: tr("Mantén el dedo sobre una portada y elige «Añadir a una lista».")) }
        }
        .navigationTitle(list?.name ?? tr("Lista"))
        .toolbar {
            Menu {
                Button { name = list?.name ?? ""; renaming = true } label: { Label(tr("Cambiar el nombre"), systemImage: "pencil") }
                Button(role: .destructive) { deleting = true } label: { Label(tr("Borrar la lista"), systemImage: "trash") }
            } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel(tr("Más opciones"))
        }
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
