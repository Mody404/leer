import LeerCore
import SwiftUI

/// Everything underlined on this device, book by book.
struct NotebookView: View {
    @EnvironmentObject private var model: AppModel
    @State private var groups: [Entry] = []
    @State private var typed = ""
    @State private var ready = false
    private struct Entry: Identifiable { var book: Book; var marks: [Mark]; var id: String { book.id } }

    private var shown: [Entry] {
        guard !typed.isEmpty else { return groups }
        return groups.compactMap { g in
            let m = g.marks.filter { "\($0.text ?? "") \($0.note ?? "")".localizedStandardContains(typed) }
            return m.isEmpty ? nil : Entry(book: g.book, marks: m)
        }
    }

    var body: some View {
        List {
            ForEach(shown) { g in
                Section {
                    ForEach(g.marks) { m in
                        VStack(alignment: .leading, spacing: 6) {
                            Highlighted(text: m.text ?? "", color: m.color ?? .amarillo, style: m.style).font(.system(.callout, design: .serif)).lineLimit(8)
                            if let n = m.note, !n.isEmpty { Text(n).font(.footnote).foregroundStyle(Color.quiet) }
                        }
                        .padding(.vertical, 4)
                        .contextMenu { Button { UIPasteboard.general.string = m.text } label: { Label("Copiar", systemImage: "doc.on.doc") } }
                    }
                } header: {
                    HStack {
                        NavigationLink(value: g.book) { Text(g.book.title).font(.headline).foregroundStyle(Color.ink) }
                        Spacer()
                        ShareLink(item: Format.notes(title: g.book.title, authors: g.book.authors, marks: g.marks)) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Compartir los de \(g.book.title)")
                    }.textCase(nil)
                }
                .listRowBackground(Color.surface)
            }
        }
        .scrollContentBackground(.hidden).background(Color.page)
        .overlay {
            if !ready { ProgressView() }
            else if groups.isEmpty { Blank(icon: "highlighter", title: "Aún no has subrayado nada", text: "Mantén el dedo sobre el texto de un libro y elige Subrayar.") }
            else if shown.isEmpty { Blank(icon: "magnifyingglass", title: "Nada con «\(typed)»") }
        }
        .searchable(text: $typed, prompt: "Buscar en tus subrayados")
        .navigationTitle("Tus subrayados")
        .task(id: model.changes) { await load() }
    }

    private func load() async {
        let all = await model.store?.highlights() ?? []
        var order: [String] = []
        for m in all where !order.contains(m.bookId) { order.append(m.bookId) }
        var out: [Entry] = []
        for id in order {
            var book = model.downloads.items.first { $0.id == id }?.book
            if book == nil { book = try? await model.api?.book(id) }
            out.append(Entry(book: book ?? Book(id: id, title: "Libro sin conexión"), marks: all.filter { $0.bookId == id }.reversed()))
        }
        if !Task.isCancelled { groups = out; ready = true }
    }
}
