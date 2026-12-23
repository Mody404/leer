import LeerCore
import SwiftUI

struct BookView: View {
    let summary: Book
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var downloads: Downloads
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(\.horizontalSizeClass) private var wide
    @State private var picture: UIImage?
    @State private var full: Book?
    @State private var progress = 0.0
    @State private var finished = false
    @State private var problem = ""
    @State private var removing = false
    @State private var wishes = 0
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
    private static let page: CGFloat = 720
    /// With very large letters the words need the whole width, on an iPad too.
    private var twoColumns: Bool { wide == .regular && !letters.isAccessibilitySize }
    private var coverWidth: CGFloat { twoColumns ? 220 : 168 }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if twoColumns { besideCover } else { underCover }
                if !problem.isEmpty { Trouble(text: problem) { await load(); await gather() } }
                if old, downloads.has(summary.id) { renewal }
                if !copies.isEmpty { copiesCard }
                rest
            }
            .frame(maxWidth: Self.page).padding(20).frame(maxWidth: .infinity)
            .background(alignment: .top) { Backdrop(book: book, picture: picture, cover: coverWidth, page: twoColumns ? Self.page : nil) }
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
        .whenBack(!problem.isEmpty || gathered < 0) { await load(); await gather() }
        // From the recap only the title is known at first, and without an author there is nothing to ask.
        .task(id: "\(online)-\(book.authors.isEmpty)") {
            guard online else { facts = nil; return }
            let this = book
            guard !this.authors.isEmpty else { return }
            let f = await FactsBook.shared.facts(for: this)
            let kinds = Genre.of(f.genres)
            if !kinds.isEmpty { await Learned.shared.note(this, kinds) }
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

    // MARK: The top of the page

    private var underCover: some View {
        VStack(spacing: 18) {
            Cover(book: book, width: coverWidth) { picture = $0 }.padding(.top, 8).padding(.bottom, 4)
            names
            if progress > 0 || finished { howFar.frame(maxWidth: 260) }
            actions
            ThumbButtons(book: book)
            if let facts, !facts.scores.isEmpty { ScoresRow(scores: facts.scores) }
        }
        .padding(.bottom, 6)
    }
    private var besideCover: some View {
        HStack(alignment: .top, spacing: 36) {
            Cover(book: book, width: coverWidth) { picture = $0 }
            VStack(alignment: .leading, spacing: 20) {
                names
                if progress > 0 || finished { howFar.frame(maxWidth: 360) }
                actions
                // Their words in line with the rest: around them there is room for the finger.
                ThumbButtons(book: book).padding(.leading, -12)
                if let facts, !facts.scores.isEmpty { ScoresRow(scores: facts.scores) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 8).padding(.bottom, 14)
    }
    private var howFar: some View {
        VStack(alignment: twoColumns ? .leading : .center, spacing: 6) {
            Meter(value: finished ? 1 : progress)
            Text(finished ? tr("Terminado") : tr("Leído: \(Format.percent(progress))"))
            if let forecast, started { Text(forecast.text).multilineTextAlignment(twoColumns ? .leading : .center) }
        }
        .font(.footnote).foregroundStyle(Color.quiet)
    }

    private var names: some View {
        VStack(alignment: twoColumns ? .leading : .center, spacing: 6) {
            Text(book.title).font(.title(twoColumns ? .largeTitle : .title2)).foregroundStyle(Color.ink).multilineTextAlignment(twoColumns ? .leading : .center).fixedSize(horizontal: false, vertical: true)
            ForEach(book.authors, id: \.self) { a in NavigationLink(value: Shelf(title: a, author: a)) { Text(a).underline(color: Color.soft).frame(minHeight: 28) } }
            // One under the other when the names are long.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { places }
                VStack(alignment: twoColumns ? .leading : .center, spacing: 2) { places }
            }
            .font(.footnote).lineLimit(1)
        }
        .foregroundStyle(Color.quiet)
    }
    @ViewBuilder private var places: some View {
        if !book.category.isEmpty { NavigationLink(value: Shelf(title: book.category, category: book.category)) { Label(book.category, systemImage: "folder").frame(minHeight: 32) } }
        if let s = book.series { NavigationLink(value: SeriesRoom(name: Series(s).name)) { Label(s, systemImage: "square.stack").frame(minHeight: 32) } }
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

    /// Everything under what can be done with it.
    @ViewBuilder private var rest: some View {
        OpinionCard(book: book, finished: finished)
        ReviewsCard(book: book)
        summaryCard
        if let e = facts?.work { ExtractCard(title: tr("Sobre la obra"), extract: e) }
        if let e = facts?.author { ExtractCard(title: e.title, extract: e, portrait: true) }
        if series.count > 1 { seriesRow }
        if !more.isEmpty, let author = book.authors.first { moreRow(author) }
        if !alike.isEmpty { alikeRow }
        Text(details).font(.footnote).foregroundStyle(Color.quiet).multilineTextAlignment(.center)
    }

    /// The three faces of the same button take each other's place.
    private var downloadButton: some View {
        let state = downloads.busy[summary.id] != nil ? 1 : downloads.has(summary.id) ? 2 : 0
        return ZStack { downloadFace }.springs(on: state)
    }
    @ViewBuilder private var downloadFace: some View {
        if let fraction = downloads.busy[summary.id] {
            Button { downloads.cancel(summary.id) } label: {
                HStack(spacing: 10) {
                    Meter(value: fraction).frame(width: 46)
                    Text("\(Int(fraction * 100)) %").monospacedDigit().lineLimit(1).rolls(on: Int(fraction * 100))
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
        return Button { wishes += 1; model.wish(book, !on) } label: { Image(systemName: on ? "bookmark.fill" : "bookmark").morphs().springs(on: on, Motion.touch).hop(on: wishes) }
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
                    Heading(title: name, more: true)
                    Text(tr("\(read) de \(series.count) leídos")).font(.footnote).foregroundStyle(Color.quiet)
                }
            }
            .buttonStyle(.plain)
            ScrollViewReader { reader in
                shelf {
                    ForEach(Array(series.enumerated()), id: \.element.id) { i, b in
                        NavigationLink(value: b) { small(b, number: i + 1) }.buttonStyle(Pressed()).disabled(b.id == summary.id).bookMenu(b).id(b.id)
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
                Heading(title: tr("Más de \(author)"), more: true)
            }
            .buttonStyle(.plain)
            shelf { ForEach(more) { b in NavigationLink(value: b) { small(b, number: nil) }.buttonStyle(Pressed()).bookMenu(b) } }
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
            Heading(title: tr("Parecidos a este"))
            shelf { ForEach(alike) { b in NavigationLink(value: b) { small(b, number: nil) }.buttonStyle(Pressed()).bookMenu(b) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
        // An opinion, a thumb or some reading of this very book changes none of the others: there is nothing to ask.
        if gathered >= 0, let what = model.changed(since: gathered), what.subtracting([this.id]).isDisjoint(with: Set((series + more + copies).map(\.id))) {
            if let i = series.firstIndex(where: { $0.id == this.id }) { series[i].progress = progress; series[i].finished = finished }
            gathered = now
            return
        }
        // With something left without an answer, it is asked again when the app comes back.
        var whole = await findCopies(of: this, api)
        var all: [Book] = series
        if let name = this.series { if let found = try? await api.series(name) { all = found } else { whole = false } }
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.2)) { series = all }
        if let author = this.authors.first {
            let r = try? await api.books(Query(author: author), page: 0)
            guard !Task.isCancelled else { return }
            let taken = Set(all.map(\.id) + [this.id])
            if let r { withAnimation(.easeOut(duration: 0.2)) { more = Array(r.items.filter { !taken.contains($0.id) }.prefix(20)) } } else { whole = false }
        }
        if alike.isEmpty {
            let hidden = await model.store?.hiddenSuggestions() ?? []
            let found = await Suggestions.like(this, hidden: hidden.union(all.map(\.id)), day: Day.today()) { try await api.books($0, page: $1) }
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { alike = found }
        }
        if !Task.isCancelled { gathered = whole ? now : -1 }
    }

    private func compare(_ b: Book) {
        old = downloads.isOld(b)
        if model.reading?.id != b.id { downloads.dropOld(b) }
    }

    /// False when the library did not answer.
    private func findCopies(of this: Book, _ api: API) async -> Bool {
        var q = Query(); q.text = this.title
        guard this.title.contains(where: { $0.isLetter || $0.isNumber }) else { return true }
        guard let r = try? await api.books(q, page: 0) else { return false }
        var found: [Book] = []
        // The list leaves out how big each one is.
        for b in Stacks.copies(of: this, in: r.items).prefix(6) { found.append((try? await api.book(b.id)) ?? b) }
        if !Task.isCancelled, found != copies { withAnimation(.easeOut(duration: 0.2)) { copies = found } }
        return true
    }

    private func mark(_ done: Bool) async {
        progress = done ? 1 : 0; finished = done
        await model.mark(book, done: done)
    }
}

extension Forecast {
    /// What is left, in round numbers.
    var time: String {
        minutes < 60 ? tr("Te quedan unos \(minutes) minutos") : minutes < 90 ? tr("Te queda alrededor de 1 hora") : tr("Te quedan unas \(Int((Double(minutes) / 60).rounded())) horas")
    }
    /// The same, with the day it would be finished when that can be told.
    var text: String {
        guard let day else { return time }
        if day == Day.today() { return tr("\(time). Lo puedes acabar hoy") }
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return time }
        return tr("\(time). A tu ritmo, lo acabas el \(date.formatted(.dateTime.day().month(.wide).locale(Language.locale)))")
    }
}

/// The colours of the cover behind the top of its page. Gone before the words begin, or only a hint of them when the words go beside the cover.
private struct Backdrop: View {
    let book: Book, picture: UIImage?
    /// How wide the cover is, which tells where it ends.
    let cover: CGFloat
    /// The width of the page when the words go beside the cover; nil when they go under it.
    let page: CGFloat?
    /// How far it goes on over the top, for the bars and for when the page is pulled down.
    private let above: CGFloat = 400

    var body: some View {
        let below: CGFloat = 28 + cover * 1.5
        GeometryReader { g in
            ZStack {
                Cover.tone(book.id)
                if let picture { Image(uiImage: picture).resizable().scaledToFill().frame(width: g.size.width, height: above + below).blur(radius: 50, opaque: true).transition(.opacity) }
            }
            .frame(width: g.size.width, height: above + below).clipped()
            .mask { down(from: above / (above + below)) }
            .mask { across(g.size.width) }
            .opacity(0.4)
        }
        .frame(height: above + below).offset(y: -above)
        .animation(.easeOut(duration: 0.3), value: picture == nil)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private func down(from top: CGFloat) -> LinearGradient {
        let stops: [Gradient.Stop] = [.init(color: .black, location: 0), .init(color: .black, location: top), .init(color: .black.opacity(0.55), location: top + (1 - top) * 0.6), .init(color: .clear, location: 1)]
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }
    private func across(_ width: CGFloat) -> LinearGradient {
        guard let page, width > 0 else { return LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 1)], startPoint: .leading, endPoint: .trailing) }
        let start: CGFloat = max(20, (width - page) / 2)
        let half: CGFloat = min(1, (start + cover * 0.5) / width), end: CGFloat = min(1, (start + cover * 1.6) / width)
        return LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: half), .init(color: .black.opacity(0.35), location: end)], startPoint: .leading, endPoint: .trailing)
    }
}
