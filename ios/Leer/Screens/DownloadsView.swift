import LeerCore
import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var model: AppModel
    @State private var selecting = false
    @State private var chosen: Set<String> = []
    /// The same books with what this person has read of each.
    @State private var mine: [String: Book] = [:]
    @State private var asking: Removal?
    @State private var strays = 0.0
    @State private var clearing = false
    @AppStorage("descargas-orden") private var order = Order.recent
    @AppStorage(Preferences.keepNextKey) private var keepNext = false
    @AppStorage(Preferences.removeFinishedKey) private var removeFinished = false
    @AppStorage(Preferences.onlyWifiKey) private var onlyWifi = true

    enum Order: String, CaseIterable { case recent, title, author, size
        var name: String { ["recent": tr("Últimos descargados"), "title": tr("Título"), "author": tr("Autor"), "size": tr("Los que más ocupan")][rawValue]! }
    }
    /// What is about to be removed, once confirmed.
    private struct Removal { var ids: Set<String>; var title: String }

    /// In their order. Worked out when it changes, and not each time the screen is drawn.
    @State private var shown: [Downloads.Item] = []
    private func sorted() -> [Downloads.Item] {
        func before(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }
        switch order {
        case .recent: return downloads.items
        case .title: return downloads.items.sorted { before($0.book.title, $1.book.title) }
        case .author: return downloads.items.sorted { before($0.book.authors.first ?? "", $1.book.authors.first ?? "") }
        case .size: return downloads.items.sorted { $0.bytes > $1.bytes }
        }
    }
    private func isDone(_ id: String) -> Bool { mine[id]?.finished == true }
    private var done: Set<String> { Set(downloads.items.map(\.id).filter { isDone($0) }) }

    var body: some View {
        List {
            if !downloads.coming.isEmpty { coming }
            if downloads.items.isEmpty {
                Section { Blank(icon: "arrow.down.circle", title: tr("Aún no has descargado ningún libro"), text: tr("Descarga un libro desde su ficha para leerlo sin conexión.")) }.listRowBackground(Color.clear)
            } else { books }
            if !selecting { automatic }
            if !selecting, strays > 0 { elsewhere }
        }
        .scrollContentBackground(.hidden).background(Color.page)
        .navigationTitle(selecting ? (chosen.isEmpty ? tr("Elige libros") : chosen.count == 1 ? tr("1 elegido") : tr("\(chosen.count) elegidos")) : tr("Descargas"))
        .toolbar { tools }
        .safeAreaInset(edge: .bottom) { if selecting { removeBar } }
        .confirmationDialog(asking?.title ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { r in
            Button(tr("Quitar del dispositivo"), role: .destructive) { remove(r.ids) }
        } message: { r in Text(tr("Se liberan \(Format.size(bytes(r.ids))). Podrás volver a descargarlos, y tu progreso y tus subrayados no se borran.")) }
        .onAppear { shown = sorted() }
        .onReceive(downloads.$items) { _ in Task { shown = sorted() } } // it is told before the change
        .onChange(of: order) { _ in shown = sorted() }
        .task(id: "\(model.changes)-\(downloads.items.count)") { await look() }
        // It goes through the disk: only when there may be something new.
        .task(id: downloads.items.count) { strays = await downloads.strays() }
        .settles(on: keepNext)
        .onChange(of: downloads.items.isEmpty) { none in if none { selecting = false } }
    }

    private var coming: some View {
        Section(tr("Descargando")) {
            ForEach(downloads.coming) { b in
                HStack(spacing: 14) {
                    Cover(book: b, width: 42)
                    VStack(alignment: .leading, spacing: 8) { Text(b.title).font(.callout.weight(.medium)).lineLimit(1); Arrival(b.id) { f in Meter(value: f ?? 0) } }
                    Button { downloads.cancel(b.id) } label: { Image(systemName: "xmark") }.buttonStyle(.icon).accessibilityLabel(tr("Cancelar la descarga de \(b.title)"))
                }
            }
            if let batch = downloads.batch {
                HStack {
                    Text(tr("\(batch.name): \(batch.done) de \(batch.total)")).font(.footnote).foregroundStyle(Color.quiet)
                    Spacer()
                    Button(tr("Cancelar la serie")) { downloads.cancelBatch() }.font(.footnote.weight(.semibold)).buttonStyle(.borderless)
                }
            }
        }
        .listRowBackground(Color.surface)
    }

    private var books: some View {
        Section {
            ForEach(shown) { item in
                if selecting {
                    Button { toggle(item.id) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: chosen.contains(item.id) ? "checkmark.circle.fill" : "circle").imageScale(.large).foregroundStyle(chosen.contains(item.id) ? Color.leaf : Color.quiet)
                            line(item)
                        }
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(chosen.contains(item.id) ? .isSelected : [])
                } else {
                    NavigationLink(value: mine[item.id] ?? item.book) { line(item) }.bookMenu(mine[item.id] ?? item.book)
                        .swipeActions { Button(tr("Quitar"), role: .destructive) { downloads.remove(item.id) } }
                }
            }
        } footer: {
            Text(downloads.items.count == 1 ? tr("1 libro, \(Format.size(downloads.totalBytes)) en total.") : tr("\(downloads.items.count) libros, \(Format.size(downloads.totalBytes)) en total."))
        }
        .listRowBackground(Color.surface)
    }
    private func line(_ item: Downloads.Item) -> some View {
        BookLine(book: item.book, detail: Format.size(item.bytes) + (isDone(item.id) ? tr(", terminado") : ""))
    }

    private var elsewhere: some View {
        Section {
            Button(tr("Borrar \(Format.size(strays)) de otros servidores"), role: .destructive) { clearing = true }
                .confirmationDialog(tr("¿Borrar esas descargas?"), isPresented: $clearing, titleVisibility: .visible) {
                    Button(tr("Borrar"), role: .destructive) { downloads.removeStrays(); strays = 0; Haptic.done() }
                } message: { Text(tr("Si alguien usa otro servidor en este dispositivo, tendrá que volver a descargar sus libros. Lo de este servidor no se toca.")) }
        } footer: { Text(tr("Son libros descargados de otro servidor, o de una dirección anterior de este.")) }
        .listRowBackground(Color.surface)
    }

    private var automatic: some View {
        Section {
            Toggle(tr("Descargar el siguiente de la serie"), isOn: $keepNext).toggleStyle(.soft)
            Toggle(tr("Quitar los libros al terminarlos"), isOn: $removeFinished).toggleStyle(.soft)
            if keepNext { Toggle(tr("Solo con Wi-Fi"), isOn: $onlyWifi).toggleStyle(.soft).transition(.opacity) }
        } header: { Text(tr("Automático")) } footer: { Text(tr("El siguiente se descarga cuando te queda poco del que estás leyendo. Los libros que descargas tú usan cualquier conexión.")) }
        .listRowBackground(Color.surface)
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            if selecting { Button(tr("Listo")) { selecting = false; chosen = [] } }
            else if !downloads.items.isEmpty {
                Menu {
                    Section { Button { chosen = []; selecting = true } label: { Label(tr("Elegir varios"), systemImage: "checkmark.circle") } }
                    Picker(tr("Orden"), selection: $order) { ForEach(Order.allCases, id: \.self) { Text($0.name).tag($0) } }
                    if !done.isEmpty { MenuErase(text: tr("Quitar los terminados (\(done.count))")) { ask(done, all: true) } }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(tr("Ordenar y quitar"))
            }
        }
    }

    private var removeBar: some View {
        HStack {
            Button(chosen.count == downloads.items.count ? tr("Ninguno") : tr("Todos")) { chosen = chosen.count == downloads.items.count ? [] : Set(downloads.items.map(\.id)) }.frame(minHeight: 44)
            Spacer()
            Button(chosen.isEmpty ? tr("Quitar") : tr("Quitar (\(Format.size(bytes(chosen))))"), role: .destructive) { ask(chosen, all: false) }.disabled(chosen.isEmpty).frame(minHeight: 44)
        }
        .font(.callout.weight(.semibold)).padding(.horizontal, 20).padding(.vertical, 4).background(.bar)
    }

    private func toggle(_ id: String) { if chosen.contains(id) { chosen.remove(id) } else { chosen.insert(id) } }
    private func bytes(_ ids: Set<String>) -> Double { downloads.items.filter { ids.contains($0.id) }.reduce(0) { $0 + $1.bytes } }
    private func ask(_ ids: Set<String>, all: Bool) {
        let what = ids.count == 1 ? tr("1 libro") : tr("\(ids.count) libros")
        asking = Removal(ids: ids, title: all ? tr("¿Quitar \(what) que ya has terminado?") : tr("¿Quitar \(what) del dispositivo?"))
    }
    private func remove(_ ids: Set<String>) {
        withAnimation { downloads.remove(ids) }
        selecting = false; chosen = []
        Haptic.done()
    }
    private func look() async {
        let books = await model.withProgress(downloads.items.map(\.book))
        if !Task.isCancelled { mine = Dictionary(books.map { ($0.id, $0) }, uniquingKeysWith: { $1 }) }
    }
}
