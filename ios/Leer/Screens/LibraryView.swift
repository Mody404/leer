import LeerCore
import SwiftUI

struct LibraryView: View {
    @State var query: Query
    let title: String
    @EnvironmentObject private var model: AppModel
    @State private var typed = ""
    @State private var books: [Book] = []
    @State private var total: Int?
    @State private var page = 0
    @State private var loading = false
    @State private var problem = ""
    @State private var categories: [LeerCore.Category] = []

    @EnvironmentObject private var look: Appearance
    private var width: CGFloat { look.shelf == .big ? 156 : 104 }
    private var columns: [GridItem] {
        look.shelf == .list ? [GridItem(.adaptive(minimum: 320), spacing: 20, alignment: .leading)] : [GridItem(.adaptive(minimum: width, maximum: width + 26), spacing: 14, alignment: .top)]
    }
    private static let statuses: [(Status, String)] = [(.all, "Todos"), (.inProgress, "En curso"), (.notStarted, "Sin empezar"), (.finished, "Terminados")]
    private static let sorts: [(Sort, String)] = [(.title, "Título"), (.author, "Autor"), (.added, "Añadidos hace poco")]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Picker("Mostrar", selection: $query.status) { ForEach(Self.statuses, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.segmented)
                if let total { Text(total == 1 ? "1 libro" : "\(total.formatted(.number.locale(Locale(identifier: "es")))) libros").font(.footnote).foregroundStyle(Color.quiet) }
                if !problem.isEmpty { Text(problem).font(.subheadline).foregroundStyle(Color.quiet).card() }
                if total == 0 { Blank(icon: "magnifyingglass", title: query.text.isEmpty ? "No hay libros aquí" : "Nada con «\(query.text)»") }
                LazyVGrid(columns: columns, spacing: look.shelf == .list ? 14 : 22) {
                    ForEach(books) { b in
                        NavigationLink(value: b) { if look.shelf == .list { line(b) } else { cell(b) } }.buttonStyle(.plain).bookMenu(b)
                            .onAppear { if b.id == books.last?.id { Task { await more() } } }
                    }
                }
                if loading { ProgressView().frame(maxWidth: .infinity).padding() }
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .background(Color.page)
        .navigationTitle(title)
        .searchable(text: $typed, placement: .navigationBarDrawer(displayMode: .always), prompt: "Título, autor o serie")
        .autocorrectionDisabled()
        .toolbar {
            Menu {
                Picker("Ver como", selection: $look.shelf) { ForEach(ShelfLayout.allCases, id: \.self) { Label($0.name, systemImage: $0.icon).tag($0) } }
                Picker("Orden", selection: $query.sort) { ForEach(Self.sorts, id: \.0) { Text($0.1).tag($0.0) } }
                if !categories.isEmpty {
                    Picker("Categoría", selection: $query.category) {
                        Text("Todas").tag(String?.none)
                        ForEach(categories, id: \.name) { Text("\($0.name) (\($0.count))").tag(Optional($0.name)) }
                    }
                    .pickerStyle(.menu)
                }
            } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
            .accessibilityLabel("Ordenar y filtrar")
        }
        .task(id: typed) {
            if typed == query.text { return }
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { query.text = typed }
        }
        .task(id: Reload(query: query, changes: model.changes)) { await load() }
        .task { categories = (try? await model.api?.categories()) ?? [] }
        .refreshable { await load() }
    }

    private struct Reload: Equatable { var query: Query; var changes: Int }

    private func cell(_ b: Book) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Cover(book: b, width: width)
            Text(b.title).font(.footnote.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
            if b.finished == true { Label("Leído", systemImage: "checkmark").font(.caption2).foregroundStyle(Color.leaf) }
            else if let p = b.progress, p > 0 { Meter(value: p) }
        }
        .frame(width: width, alignment: .leading)
        .accessibilityElement(children: .ignore).accessibilityLabel(b.title).accessibilityAddTraits(.isButton)
    }

    private func line(_ b: Book) -> some View {
        HStack(spacing: 14) {
            Cover(book: b, width: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(b.title).font(.callout.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                Text([b.authors.joined(separator: ", "), b.series].compactMap { $0 }.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet).lineLimit(1)
                if b.finished == true { Label("Leído", systemImage: "checkmark").font(.caption2).foregroundStyle(Color.leaf) }
                else if let p = b.progress, p > 0 { Meter(value: p).frame(maxWidth: 160) }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(b.title).accessibilityAddTraits(.isButton)
    }

    private func load() async {
        guard let api = model.api else { return }
        let asked = query
        loading = true
        defer { loading = false }
        do {
            let first = try await api.books(asked, page: 0)
            guard asked == query, !Task.isCancelled else { return }
            books = first.items; total = first.total; page = 0; problem = ""
        } catch {
            if !Task.isCancelled { problem = model.message(error) }
        }
    }
    private func more() async {
        guard let api = model.api, !loading, let total, books.count < total else { return }
        let asked = query
        loading = true
        defer { loading = false }
        guard let next = try? await api.books(asked, page: page + 1), asked == query else { return }
        let have = Set(books.map(\.id))
        books += next.items.filter { !have.contains($0.id) }
        page += 1
    }
}
