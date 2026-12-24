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
    @State private var plan: Plan?
    @State private var planning = false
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
            .background(alignment: .top) { Backdrop(book: book, picture: picture, cover: coverWidth, wide: twoColumns) }
        }
        .background(Color.page)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                wishButton
                Menu {
                    Section {
                        Button { Task { await mark(!finished) } } label: { Label(finished ? tr("Marcar como no leído") : tr("Marcar como terminado"), systemImage: finished ? "arrow.uturn.backward" : "checkmark") }
                        if !finished { Button { planning = true } label: { Label(plan == nil ? tr("Terminar para un día") : tr("Cambiar el plan"), systemImage: "calendar") } }
                        ListMenu(books: [book])
                    }
                    Section {
                        Button { model.recommending = summary } label: { Label(tr("Recomendar a alguien"), systemImage: "paperplane") }
                        ShareLink(item: card) { Label(tr("Compartir título y autor"), systemImage: "square.and.arrow.up") }
                        if let file, downloads.has(summary.id) { ShareLink(item: file) { Label(tr("Compartir el archivo"), systemImage: "doc") } }
                    }
                    Section {
                        Button { model.reporting = summary } label: { Label(tr("Avisar de un problema"), systemImage: "exclamationmark.bubble") }
                        if model.user?.role == .admin { NavigationLink(value: Managing(id: summary.id)) { Label(tr("Editar el libro"), systemImage: "pencil") } }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(tr("Más opciones"))
            }
        }
        .confirmationDialog(tr("¿Quitar la descarga?"), isPresented: $removing, titleVisibility: .visible) { Button(tr("Quitar descarga"), role: .destructive) { downloads.remove(summary.id) } } message: { Text(tr("Podrás volver a descargarlo. Tu progreso y tus subrayados no se borran.")) }
        .task(id: model.changes) { await load(); await gather() }
        .task(id: "\(model.changes)-\(planning)") { plan = await model.store?.plan(summary.id) }
        .sheet(isPresented: $planning) { PlanSheet(book: book, progress: progress, plan: plan) }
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

    /// What there is to know at a glance, without what is not known.
    private var figures: [(name: String, value: String)] {
        var out: [(name: String, value: String)] = []
        if let n = facts?.pages { out.append((tr("Páginas"), "~" + n.formatted(.number.locale(Language.locale)))) }
        if let y = book.year ?? facts?.year.map(String.init), !y.isEmpty { out.append((tr("Año"), String(y.prefix(4)))) }
        out.append((tr("Formato"), book.format.rawValue.uppercased()))
        if let b = book.sizeBytes { out.append((tr("Tamaño"), Format.size(b))) }
        return out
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
        VStack(spacing: 20) {
            Cover(book: book, width: coverWidth) { picture = $0 }.padding(.top, 8).padding(.bottom, 2)
            names
            if progress > 0 || finished { howFar.frame(maxWidth: 260) }
            actions
            ThumbButtons(book: book)
            glance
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
                ThumbButtons(book: book)
                glance
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 8).padding(.bottom, 14)
    }
    /// The figures of the book, and what others think of it.
    @ViewBuilder private var glance: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                ForEach(Array(figures.enumerated()), id: \.element.name) { i, f in
                    if i > 0 { Rectangle().fill(Color.quiet.opacity(0.25)).frame(width: 1, height: 26).accessibilityHidden(true) }
                    figure(f.name, f.value).padding(.leading, i == 0 && twoColumns ? 0 : 16).padding(.trailing, 16)
                }
            }
            VStack(alignment: twoColumns ? .leading : .center, spacing: 10) { ForEach(figures, id: \.name) { f in figure(f.name, f.value) } }
        }
        if let facts, !facts.scores.isEmpty { ScoresRow(scores: facts.scores) }
    }
    private func figure(_ name: String, _ value: String) -> some View {
        VStack(alignment: twoColumns ? .leading : .center, spacing: 2) {
            Text(value).font(.callout.weight(.semibold)).monospacedDigit().foregroundStyle(Color.ink)
            Text(name).font(.caption).foregroundStyle(Color.quiet)
        }
        .lineLimit(1).fixedSize().accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(value)
    }
    private var howFar: some View {
        VStack(alignment: twoColumns ? .leading : .center, spacing: 6) {
            Meter(value: finished ? 1 : progress)
            Text(finished ? tr("Terminado") : tr("Leído: \(Format.percent(progress))"))
            if let forecast, started { Text(forecast.text).multilineTextAlignment(twoColumns ? .leading : .center) }
            if !finished, let plan, let goal = Goal(plan, progress: progress) {
                Button { planning = true } label: { Label(goal.text, systemImage: "calendar").font(.footnote.weight(.semibold)).foregroundStyle(Color.leaf).frame(minHeight: 32).contentShape(Rectangle()) }.buttonStyle(Pressed())
            }
        }
        .font(.footnote).foregroundStyle(Color.quiet)
    }

    private var names: some View {
        VStack(alignment: twoColumns ? .leading : .center, spacing: 6) {
            Text(book.title).font(.title(twoColumns ? .largeTitle : .title2)).foregroundStyle(Color.ink).multilineTextAlignment(twoColumns ? .leading : .center).fixedSize(horizontal: false, vertical: true)
            ForEach(book.authors, id: \.self) { a in NavigationLink(value: Shelf(title: a, author: a)) { Text(a).font(.callout.weight(.medium)).foregroundStyle(Color.leaf).frame(minHeight: 32).contentShape(Rectangle()) }.buttonStyle(Pressed()) }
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
            Button { model.read(book) } label: { Label(started ? tr("Continuar") : tr("Leer"), systemImage: "book.fill").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity) }.buttonStyle(.main)
            downloadButton
        }
        .frame(maxWidth: 420)
    }

    /// Everything under what can be done with it.
    @ViewBuilder private var rest: some View {
        // Once read, what one thought of it; before, what it is about.
        if finished { OpinionCard(book: book, finished: true) }
        summaryCard
        if !finished { OpinionCard(book: book, finished: false) }
        ReviewsCard(book: book)
        if let e = facts?.work { ExtractCard(title: tr("Sobre la obra"), extract: e) }
        if let e = facts?.author { ExtractCard(title: e.title, extract: e, portrait: true) }
        if series.count > 1 { seriesRow }
        if !more.isEmpty, let author = book.authors.first { moreRow(author) }
        if !alike.isEmpty { alikeRow }
    }

    /// The three faces of the same button take each other's place.
    private var downloadButton: some View {
        let state = downloads.going.contains(summary.id) ? 1 : downloads.has(summary.id) ? 2 : 0
        return ZStack { downloadFace }.springs(on: state)
    }
    @ViewBuilder private var downloadFace: some View {
        if downloads.going.contains(summary.id) {
            Arrival(summary.id) { f in
                let percent = Format.percent(f ?? 0)
                Button { downloads.cancel(summary.id) } label: {
                    HStack(spacing: 10) {
                        Meter(value: f ?? 0).frame(width: 46)
                        Text(percent).monospacedDigit().lineLimit(1).rolls(on: percent)
                        Image(systemName: "xmark").imageScale(.small)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.second).accessibilityLabel(tr("Cancelar descarga")).accessibilityValue(percent)
            }
        } else if downloads.has(summary.id) {
            Button { removing = true } label: { Label(tr("Descargado"), systemImage: "checkmark").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity) }
                .buttonStyle(.second).accessibilityLabel(tr("Quitar descarga"))
        } else {
            Button { model.keep(book) } label: { Label(tr("Descargar"), systemImage: "arrow.down").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity) }.buttonStyle(.second)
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
            Button(tr("Descargar la nueva")) { model.keepAgain(book) }.buttonStyle(.quiet).disabled(coming)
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
                .buttonStyle(.row)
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
            Text((number.map { "\($0). " } ?? "") + b.title).font(.caption.weight(here ? .bold : .regular)).foregroundStyle(Color.ink).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
            // All the same height, whatever each has to say: the row takes that of the first, and the rest were cut off.
            ZStack(alignment: .topLeading) {
                Text(" ").font(.caption2).accessibilityHidden(true)
                if here { Text(tr("Este libro")).font(.caption2).foregroundStyle(Color.quiet) } else { ReadState(book: b) }
            }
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
        async let twins = findCopies(of: this, api)
        async let saga = this.series == nil ? [] : try? api.series(this.series ?? "")
        async let others = this.authors.isEmpty ? nil : try? api.books(Query(author: this.authors[0]), page: 0)
        var whole = await twins
        if let found = await saga { if found != series, !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { series = found } } } else { whole = false }
        let all = series, theirs = await others
        guard !Task.isCancelled else { return }
        if let theirs {
            let taken = Set(all.map(\.id) + copies.map(\.id) + [this.id])
            withAnimation(.easeOut(duration: 0.2)) { more = Array(theirs.items.filter { !taken.contains($0.id) }.prefix(20)) }
        } else if !this.authors.isEmpty { whole = false }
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
        minutes == 1 ? tr("Te queda alrededor de 1 minuto") : minutes < 60 ? tr("Te quedan unos \(minutes) minutos") : minutes < 90 ? tr("Te queda alrededor de 1 hora") : tr("Te quedan unas \(Int((Double(minutes) / 60).rounded())) horas")
    }
    /// The same, with the day it would be finished when that can be told.
    var text: String {
        guard let day else { return time }
        if day == Day.today() { return tr("\(time). Lo puedes acabar hoy") }
        guard let name = Day.said(day) else { return time }
        return tr("\(time). A tu ritmo, lo acabas el \(name)")
    }
}

/// The colours of the cover behind the top of its page, from side to side, gone before the words begin or, when these go beside the cover, only a breath of them.
private struct Backdrop: View {
    let book: Book, picture: UIImage?
    /// How wide the cover is, which tells where it ends.
    let cover: CGFloat
    let wide: Bool
    @State private var wash: UIImage?
    @Environment(\.accessibilityReduceMotion) private var still
    /// How far it goes on over the top, for the bars and for when the page is pulled down.
    private let above: CGFloat = 400

    var body: some View {
        let below: CGFloat = 28 + cover * (wide ? 1.1 : 1.5)
        ZStack {
            Cover.tone(book.id)
            if let wash { Image(uiImage: wash).resizable().interpolation(.high).transition(.opacity) }
        }
        .frame(maxWidth: .infinity).frame(height: above + below)
        .mask { fade(from: above / (above + below)) }
        .opacity(wide ? 0.24 : 0.4)
        .offset(y: -above)
        .task(id: picture) {
            guard let picture else { return }
            let small = await Task.detached(priority: .userInitiated) { Self.blurred(picture) }.value
            if !Task.isCancelled { withAnimation(still ? nil : .easeOut(duration: 0.3)) { wash = small } }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    /// Softly at both ends, or its edge would be seen.
    private func fade(from top: CGFloat) -> LinearGradient {
        let steps: [(at: CGFloat, left: Double)] = [(0, 1), (0.15, 0.94), (0.35, 0.72), (0.55, 0.42), (0.75, 0.17), (0.9, 0.04), (1, 0)]
        var stops: [Gradient.Stop] = [.init(color: .black, location: 0)]
        for s in steps { stops.append(.init(color: .black.opacity(s.left), location: top + (1 - top) * s.at)) }
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }
    /// Made so small that only the colours are left, once: a blur as large as the page would be worked out again at every step of the scroll.
    nonisolated private static func blurred(_ picture: UIImage) -> UIImage {
        func at(_ size: CGSize, _ i: UIImage) -> UIImage {
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1; f.opaque = true
            return UIGraphicsImageRenderer(size: size, format: f).image { c in c.cgContext.interpolationQuality = .high; i.draw(in: CGRect(origin: .zero, size: size)) }
        }
        return at(CGSize(width: 48, height: 72), at(CGSize(width: 4, height: 6), picture))
    }
}
