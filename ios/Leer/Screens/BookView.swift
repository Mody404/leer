import LeerCore
import SwiftUI

struct BookView: View {
    let summary: Book
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var downloads: Downloads
    @Environment(\.dynamicTypeSize) private var letters
    @State private var full: Book?
    @State private var progress = 0.0
    @State private var finished = false
    @State private var problem = ""
    @State private var removing = false
    @State private var series: [Book] = []
    @State private var more: [Book] = []
    @State private var gathered = -1

    private var book: Book { full ?? downloads.book(summary.id) ?? summary }
    private var started: Bool { progress > 0 && !finished }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Cover(book: book, width: 168).padding(.top, 8)
                names
                if progress > 0 || finished {
                    VStack(spacing: 6) { Meter(value: finished ? 1 : progress); Text(finished ? "Terminado" : "Leído: \(Format.percent(progress))").font(.footnote).foregroundStyle(Color.quiet) }.frame(maxWidth: 260)
                }
                actions
                if !problem.isEmpty { Trouble(text: problem) { await load() } }
                if let text = book.description, !text.isEmpty { Text(Note.text(text)).font(.system(.body, design: .serif)).lineSpacing(4).textSelection(.enabled).card() }
                if series.count > 1 { seriesRow }
                if !more.isEmpty, let author = book.authors.first { moreRow(author) }
                Text(details).font(.footnote).foregroundStyle(Color.quiet)
            }
            .frame(maxWidth: 620).padding(20).frame(maxWidth: .infinity)
        }
        .background(Color.page)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                wishButton
                Menu {
                    Button { Task { await mark(!finished) } } label: { Label(finished ? "Marcar como no leído" : "Marcar como terminado", systemImage: finished ? "arrow.uturn.backward" : "checkmark") }
                    ShareLink(item: card) { Label("Compartir título y autor", systemImage: "square.and.arrow.up") }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("Más opciones")
            }
        }
        .confirmationDialog("¿Quitar la descarga?", isPresented: $removing, titleVisibility: .visible) { Button("Quitar descarga", role: .destructive) { downloads.remove(summary.id) } } message: { Text("Podrás volver a descargarlo. Tu progreso y tus subrayados no se borran.") }
        .task(id: model.changes) { await load(); await gather() }
    }

    private var details: String {
        [book.format.rawValue.uppercased(), book.sizeBytes.map(Format.size), book.year].compactMap { $0 }.joined(separator: ", ")
    }
    private var card: String { book.authors.isEmpty ? book.title : "«\(book.title)», de \(book.authors.joined(separator: ", "))" }

    private var names: some View {
        VStack(spacing: 6) {
            Text(book.title).font(.title(.title2)).foregroundStyle(Color.ink).multilineTextAlignment(.center)
            ForEach(book.authors, id: \.self) { a in NavigationLink(value: Shelf(title: a, author: a)) { Text(a).underline(color: Color.soft).frame(minHeight: 28) } }
            HStack(spacing: 14) {
                if !book.category.isEmpty { NavigationLink(value: Shelf(title: book.category, category: book.category)) { Label(book.category, systemImage: "folder") } }
                if let s = book.series { NavigationLink(value: SeriesRoom(name: Series(s).name)) { Label(s, systemImage: "square.stack") } }
            }
            .font(.footnote).lineLimit(1).frame(minHeight: 28)
        }
        .foregroundStyle(Color.quiet)
    }

    private var actions: some View {
        let big = letters.isAccessibilitySize
        let layout: AnyLayout = big ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Button { model.read(book) } label: { Label(started ? "Continuar" : "Leer", systemImage: "book.fill").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity) }.buttonStyle(Filled())
            downloadButton
        }
        .frame(maxWidth: 420)
    }

    @ViewBuilder private var downloadButton: some View {
        if let fraction = downloads.busy[summary.id] {
            Button { downloads.cancel(summary.id) } label: {
                HStack(spacing: 10) {
                    Meter(value: fraction).frame(width: 46)
                    Text("\(Int(fraction * 100)) %").monospacedDigit().lineLimit(1)
                    Image(systemName: "xmark").imageScale(.small)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(Filled(secondary: true)).accessibilityLabel("Cancelar descarga").accessibilityValue("\(Int(fraction * 100)) %")
        } else if downloads.has(summary.id) {
            Button { removing = true } label: { Label("Descargado", systemImage: "checkmark").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity) }
                .buttonStyle(Filled(secondary: true)).accessibilityLabel("Quitar descarga")
        } else {
            Button { model.keep(book) } label: { Label("Descargar", systemImage: "arrow.down").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity) }.buttonStyle(Filled(secondary: true))
        }
    }

    private var wishButton: some View {
        let on = model.isWished(summary.id)
        return Button { model.wish(book, !on) } label: { Image(systemName: on ? "bookmark.fill" : "bookmark") }
            .accessibilityLabel(on ? "Quitar de Quiero leer" : "Añadir a Quiero leer")
    }

    // MARK: The rest of the series, and of the author

    private var seriesRow: some View {
        let name = Series(book.series ?? "").name
        let read = series.filter { $0.finished == true }.count
        return VStack(alignment: .leading, spacing: 14) {
            NavigationLink(value: SeriesRoom(name: name)) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) { Text(name).font(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet) }
                    Text("\(read) de \(series.count) leídos").font(.footnote).foregroundStyle(Color.quiet)
                }
            }
            .buttonStyle(.plain)
            ScrollViewReader { reader in
                shelf {
                    ForEach(Array(series.enumerated()), id: \.element.id) { i, b in
                        NavigationLink(value: b) { small(b, number: i + 1) }.buttonStyle(.plain).disabled(b.id == summary.id).bookMenu(b).id(b.id)
                    }
                }
                .onAppear { reader.scrollTo(summary.id, anchor: .center) }
            }
            SeriesDownload(name: name, books: series)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func moreRow(_ author: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink(value: Shelf(title: author, author: author)) {
                HStack(spacing: 6) { Text("Más de \(author)").font(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet) }
            }
            .buttonStyle(.plain)
            shelf { ForEach(more) { b in NavigationLink(value: b) { small(b, number: nil) }.buttonStyle(.plain).bookMenu(b) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func shelf(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView(.horizontal, showsIndicators: false) { LazyHStack(alignment: .top, spacing: 14) { content() }.padding(.horizontal, 20).padding(.bottom, 10) }
            .padding(.horizontal, -20)
    }

    private func small(_ b: Book, number: Int?) -> some View {
        let here = b.id == summary.id
        return VStack(alignment: .leading, spacing: 7) {
            Cover(book: b, width: 84)
            Text((number.map { "\($0). " } ?? "") + b.title).font(.caption.weight(here ? .bold : .regular)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
            if here { Text("Este libro").font(.caption2).foregroundStyle(Color.quiet) } else { ReadState(book: b) }
        }
        .frame(width: 84, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Loading

    private func load() async {
        do {
            if let b = try await model.api?.book(summary.id) { full = b; model.remember(b) }
            problem = ""
        } catch {
            let answer = error as? APIError, status = answer?.fromServer == true ? answer?.status : nil
            if status == 401 { _ = model.message(error) }
            else if status == 404 { problem = downloads.has(summary.id) ? "" : "Este libro ya no está en la biblioteca." }
            else if !Task.isCancelled, !downloads.has(summary.id) { problem = model.message(error) }
        }
        let mine = await model.store?.position(summary.id)
        // A position this device has not sent yet is newer than anything the server knows.
        let unsent = await model.store?.isDirty(summary.id) ?? false
        let useMine = mine != nil && (book.progress == nil || unsent || full == nil)
        progress = (useMine ? mine?.progress : book.progress) ?? 0
        finished = (useMine ? mine?.finished : book.finished) ?? false
    }

    /// What goes under the book. Not worth a word when it cannot be had.
    private func gather() async {
        guard let api = model.api, gathered != model.changes else { return }
        let now = model.changes, this = book
        var all: [Book] = series
        if let name = this.series, let found = try? await api.series(name) { all = found }
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.2)) { series = all }
        if let author = this.authors.first, let r = try? await api.books(Query(author: author), page: 0) {
            let taken = Set(all.map(\.id) + [this.id])
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { more = Array(r.items.filter { !taken.contains($0.id) }.prefix(20)) }
        }
        if !Task.isCancelled { gathered = now }
    }

    private func mark(_ done: Bool) async {
        progress = done ? 1 : 0; finished = done
        await model.mark(book, done: done)
    }
}
