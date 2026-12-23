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
    @State private var copies: [Book] = []
    @State private var file: URL?
    /// The library has a newer file than the one downloaded.
    @State private var old = false
    @State private var facts: Facts?
    @State private var forecast: Forecast?
    @State private var alike: [Book] = []
    @AppStorage(FactsBook.key) private var online = true

    private var book: Book { full ?? model.localBook(summary.id) ?? summary }
    /// Until its file is in place, which is a little after it has all arrived.
    private var coming: Bool { downloads.coming.contains { $0.id == summary.id } }
    private var started: Bool { progress > 0 && !finished }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Cover(book: book, width: 168).padding(.top, 8)
                names
                if progress > 0 || finished {
                    VStack(spacing: 6) { Meter(value: finished ? 1 : progress); Text(finished ? tr("Terminado") : tr("Leído: \(Format.percent(progress))")).font(.footnote).foregroundStyle(Color.quiet)
                        if let forecast, started { Text(Self.say(forecast)).font(.footnote).foregroundStyle(Color.quiet).multilineTextAlignment(.center) }
                    }.frame(maxWidth: 260)
                }
                actions
                ThumbButtons(book: book)
                if let facts, !facts.scores.isEmpty { ScoresRow(scores: facts.scores) }
                if !problem.isEmpty { Trouble(text: problem) { await load() } }
                if old, downloads.has(summary.id) { renewal }
                if !copies.isEmpty { copiesCard }
                OpinionCard(book: book, finished: finished)
                ReviewsCard(book: book)
                summaryCard
                if let e = facts?.work { ExtractCard(title: tr("Sobre la obra"), extract: e) }
                if let e = facts?.author { ExtractCard(title: e.title, extract: e, portrait: true) }
                if series.count > 1 { seriesRow }
                if !more.isEmpty, let author = book.authors.first { moreRow(author) }
                if !alike.isEmpty { alikeRow }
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
                    Button { Task { await mark(!finished) } } label: { Label(finished ? tr("Marcar como no leído") : tr("Marcar como terminado"), systemImage: finished ? "arrow.uturn.backward" : "checkmark") }
                    ListMenu(books: [book])
                    Button { model.recommending = summary } label: { Label(tr("Recomendar a alguien"), systemImage: "paperplane") }
                    Button { model.reporting = summary } label: { Label(tr("Avisar de un problema"), systemImage: "exclamationmark.bubble") }
                    if model.user?.role == .admin { NavigationLink(value: Managing(id: summary.id)) { Label(tr("Editar el libro"), systemImage: "pencil") } }
                    ShareLink(item: card) { Label(tr("Compartir título y autor"), systemImage: "square.and.arrow.up") }
                    if let file, downloads.has(summary.id) { ShareLink(item: file) { Label(tr("Compartir el archivo"), systemImage: "doc") } }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(tr("Más opciones"))
            }
        }
        .confirmationDialog(tr("¿Quitar la descarga?"), isPresented: $removing, titleVisibility: .visible) { Button(tr("Quitar descarga"), role: .destructive) { downloads.remove(summary.id) } } message: { Text(tr("Podrás volver a descargarlo. Tu progreso y tus subrayados no se borran.")) }
        .task(id: model.changes) { await load(); await gather() }
        .whenBack(!problem.isEmpty) { await load() }
        .task(id: online) {
            guard online else { facts = nil; return }
            let f = await FactsBook.shared.facts(for: summary)
            let kinds = Genre.of(f.genres)
            if !kinds.isEmpty { await Learned.shared.note(summary, kinds) }
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { facts = f } }
        }
        .task(id: !coming && downloads.has(summary.id)) {
            file = downloads.has(summary.id) ? downloads.toShare(book) : nil
            if let full { old = downloads.isOld(full) }
        }
    }

    private var details: String {
        [book.format.rawValue.uppercased(), book.sizeBytes.map(Format.size), facts?.pages.map { tr("unas \($0) páginas") }, book.year ?? facts?.year.map(String.init)].compactMap { $0 }.joined(separator: ", ")
    }
    /// What the library says of it or, when that is little or nothing, what the publisher does.
    @ViewBuilder private var summaryCard: some View {
        let mine = Note.text(book.description ?? "")
        if mine.count < 120, let s = facts?.summary, s.count > mine.count { SummaryCard(text: s, source: "Apple Books", link: facts?.summaryLink, genres: facts?.genres ?? []) }
        else if !mine.isEmpty { SummaryCard(text: mine, source: nil, link: nil, genres: facts?.genres ?? []) }
    }
    private var card: String { book.authors.isEmpty ? book.title : tr("«\(book.title)», de \(book.authors.joined(separator: ", "))") }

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
            Button { model.read(book) } label: { Label(started ? tr("Continuar") : tr("Leer"), systemImage: "book.fill").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity) }.buttonStyle(Filled())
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
            .buttonStyle(Filled(secondary: true)).accessibilityLabel(tr("Cancelar descarga")).accessibilityValue("\(Int(fraction * 100)) %")
        } else if downloads.has(summary.id) {
            Button { removing = true } label: { Label(tr("Descargado"), systemImage: "checkmark").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity) }
                .buttonStyle(Filled(secondary: true)).accessibilityLabel(tr("Quitar descarga"))
        } else {
            Button { model.keep(book) } label: { Label(tr("Descargar"), systemImage: "arrow.down").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity) }.buttonStyle(Filled(secondary: true))
        }
    }

    private var wishButton: some View {
        let on = model.isWished(summary.id)
        return Button { model.wish(book, !on) } label: { Image(systemName: on ? "bookmark.fill" : "bookmark") }
            .accessibilityLabel(on ? tr("Quitar de Quiero leer") : tr("Añadir a Quiero leer"))
    }

    private var renewal: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Hay una versión nueva del archivo")).font(.headline)
            Text(tr("La que tienes descargada se cambia cuando la nueva haya llegado entera.")).font(.footnote).foregroundStyle(Color.quiet)
            Button(tr("Descargar la nueva")) { model.keepAgain(book) }.font(.subheadline.weight(.semibold)).frame(minHeight: 44).disabled(coming)
        }
        .card()
    }

    /// The same title in another file.
    private var copiesCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(copies.count == 1 ? tr("Hay otra copia") : tr("Hay otras \(copies.count) copias")).font(.headline)
            ForEach(copies) { b in
                NavigationLink(value: b) {
                    HStack(spacing: 12) {
                        Image(systemName: b.format == .pdf ? "doc.richtext" : "book").foregroundStyle(Color.quiet).frame(width: 26).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text([b.format.rawValue.uppercased(), b.sizeBytes.map(Format.size), b.year, b.category].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")).foregroundStyle(Color.ink)
                            if b.finished == true { Text(tr("Leído")).font(.footnote).foregroundStyle(Color.quiet) } else if let p = b.progress, p > 0 { Text(tr("Leído: \(Format.percent(p))")).font(.footnote).foregroundStyle(Color.quiet) }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet).accessibilityHidden(true)
                    }
                    .font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    // MARK: The rest of the series, and of the author

    private var seriesRow: some View {
        let name = Series(book.series ?? "").name
        let read = series.filter { $0.finished == true }.count
        return VStack(alignment: .leading, spacing: 14) {
            NavigationLink(value: SeriesRoom(name: name)) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) { Text(name).font(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet) }
                    Text(tr("\(read) de \(series.count) leídos")).font(.footnote).foregroundStyle(Color.quiet)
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
                HStack(spacing: 6) { Text(tr("Más de \(author)")).font(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet) }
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
            if here { Text(tr("Este libro")).font(.caption2).foregroundStyle(Color.quiet) } else { ReadState(book: b) }
        }
        .frame(width: 84, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var alikeRow: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Parecidos a este")).font(.headline).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            shelf { ForEach(alike) { b in NavigationLink(value: b) { small(b, number: nil) }.buttonStyle(.plain).bookMenu(b) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func say(_ f: Forecast) -> String {
        let left = f.minutes < 60 ? tr("Te quedan unos \(f.minutes) minutos") : f.minutes < 90 ? tr("Te queda alrededor de 1 hora") : tr("Te quedan unas \(Int((Double(f.minutes) / 60).rounded())) horas")
        guard let d = f.day else { return left }
        let today = Day.today()
        if d == today { return tr("\(left). Lo puedes acabar hoy") }
        let p = d.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return left }
        return tr("\(left). A tu ritmo, lo acabas el \(date.formatted(.dateTime.day().month(.wide).locale(Language.locale)))")
    }
    private func foresee() async {
        guard started, let store = model.store, let seconds = BookClock.load(user: model.user?.id ?? 0, book: summary.id)?.total else { forecast = nil; return }
        forecast = Forecast(progress: progress, seconds: Double(seconds), lately: await store.dailySeconds(last: 7, until: Day.today()), today: Day.today())
    }

    // MARK: Loading

    private func load() async {
        do {
            if let b = try await model.api?.book(summary.id) { full = b; model.remember(b); compare(b) }
            problem = ""
        } catch {
            let answer = error as? APIError, status = answer?.fromServer == true ? answer?.status : nil
            if status == 401 { _ = model.message(error) }
            else if status == 404 { problem = downloads.has(summary.id) ? "" : tr("Este libro ya no está en la biblioteca.") }
            else if !Task.isCancelled, !downloads.has(summary.id) { problem = model.message(error) }
        }
        let mine = await model.store?.position(summary.id)
        // A position this device has not sent yet is newer than anything the server knows.
        let unsent = await model.store?.isDirty(summary.id) ?? false
        let useMine = mine != nil && (book.progress == nil || unsent || full == nil)
        progress = (useMine ? mine?.progress : book.progress) ?? 0
        finished = (useMine ? mine?.finished : book.finished) ?? false
        await foresee()
    }

    /// What goes under the book. Not worth a word when it cannot be had.
    private func gather() async {
        guard let api = model.api, gathered != model.changes else { return }
        let now = model.changes, this = book
        await findCopies(of: this, api)
        var all: [Book] = series
        if let name = this.series, let found = try? await api.series(name) { all = found }
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.2)) { series = all }
        if let author = this.authors.first, let r = try? await api.books(Query(author: author), page: 0) {
            let taken = Set(all.map(\.id) + [this.id])
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { more = Array(r.items.filter { !taken.contains($0.id) }.prefix(20)) }
        }
        if alike.isEmpty {
            let hidden = await model.store?.hiddenSuggestions() ?? []
            let found = await Suggestions.like(this, hidden: hidden.union(all.map(\.id)), day: Day.today()) { try await api.books($0, page: $1) }
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { alike = found }
        }
        if !Task.isCancelled { gathered = now }
    }

    private func compare(_ b: Book) {
        old = downloads.isOld(b)
        if model.reading?.id != b.id { downloads.dropOld(b) }
    }

    private func findCopies(of this: Book, _ api: API) async {
        var q = Query(); q.text = this.title
        guard this.title.contains(where: { $0.isLetter || $0.isNumber }), let r = try? await api.books(q, page: 0) else { return }
        var found: [Book] = []
        // The list leaves out how big each one is.
        for b in Stacks.copies(of: this, in: r.items).prefix(6) { found.append((try? await api.book(b.id)) ?? b) }
        if !Task.isCancelled, found != copies { withAnimation(.easeOut(duration: 0.2)) { copies = found } }
    }

    private func mark(_ done: Bool) async {
        progress = done ? 1 : 0; finished = done
        await model.mark(book, done: done)
    }
}
