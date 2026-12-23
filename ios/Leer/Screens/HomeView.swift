import LeerCore
import SwiftUI

/// The parts of the first screen that can be moved or hidden.
enum HomePart: String, CaseIterable {
    case current = "curso", goal = "meta", wished = "quiero", ideas = "parati", forgotten = "olvidados", surprise = "sorpresa", quote = "frase", mine = "tus-autores", new = "recientes"
    var name: String {
        switch self {
        case .current: return tr("También en curso")
        case .goal: return tr("Meta diaria")
        case .wished: return tr("Quiero leer")
        case .ideas: return tr("Para ti")
        case .forgotten: return tr("Los dejaste a medias")
        case .surprise: return tr("Sorpréndeme con un libro")
        case .quote: return tr("Una frase que subrayaste")
        case .mine: return tr("Novedades de tus autores")
        case .new: return tr("Recién llegados")
        }
    }
    static var ids: [String] { allCases.map(\.rawValue) }
}

struct HomeView: View {
    @ObservedObject private var notifier = Notifier.shared
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var wide
    @Environment(\.dynamicTypeSize) private var letters
    @State private var home: Home?
    /// Read last on this device, and not sent yet.
    @State private var pending: Book?
    /// Finished without the server knowing.
    @State private var gone: Set<String> = []
    @State private var unsent: [String: Double] = [:]
    @State private var problem = ""
    @State private var ideas: [Suggestion] = []
    @State private var ideasFor = ""
    @State private var thinking = false
    @State private var forgotten: [Book] = []
    @State private var week: [DayAmount] = []
    @State private var streak = 0
    @State private var choosing = false
    @State private var arranging = false
    @State private var seen: (changes: Int, at: Date)?
    @AppStorage("meta") private var goal = 20
    @AppStorage("inicio") private var saved = ""
    @AppStorage("consejos-vistos") private var hintsSeen = false
    @AppStorage("ideas-vuelta") private var turn = 0

    private struct Ideas: Codable { var key: String; var list: [Suggestion] }

    private func progress(_ b: Book) -> Double { unsent[b.id] ?? b.progress ?? 0 }
    private var parts: [HomePart] { Arrangement(saved, all: HomePart.ids).shown.compactMap(HomePart.init) }
    /// What the server says, put right with what it does not know yet.
    private var current: [Book] {
        let known = (home?.continueReading ?? []).filter { $0.id != pending?.id && !gone.contains($0.id) }
        return (pending.map { [$0] } ?? []) + known
    }
    private var others: [Book] { Array(current.dropFirst()) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                // On an iPad the tabs are at the top, and these beside them would push some out of sight.
                if wide == .regular { HStack(spacing: 10) { ways.labelStyle(.titleAndIcon).font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(minHeight: 40).foregroundStyle(Color.ink).background(Color.surface, in: Capsule()) } }
                if !problem.isEmpty { Trouble(text: problem) { await load() } }
                if home == nil && pending == nil && problem.isEmpty { placeholder }
                if let first = current.first { hero(first) }
                if home != nil, current.isEmpty { empty }
                if !hintsSeen, home != nil { hints }
                ForEach(parts, id: \.self) { p in part(p) }
                if home != nil {
                    Button { arranging = true } label: { Label(tr("Elegir qué sale aquí"), systemImage: "slider.horizontal.3").font(.footnote).foregroundStyle(Color.quiet).frame(maxWidth: .infinity, minHeight: 44) }
                }
            }
            .buttonStyle(.plain).padding(.vertical, 12).padding(.horizontal, 20)
        }
        .background(Color.page)
        .navigationTitle(tr("Leyendo"))
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) { if wide != .regular { ways } }
        }
        .sheet(isPresented: $arranging) { ArrangeHome(saved: $saved) }
        .refreshable { await load() }
        .whenBack(!problem.isEmpty) { await load() }
        .task(id: model.changes) { await loadIfNeeded() }
        .onChange(of: goal) { _ in Task { await loadTime() } }
    }

    @ViewBuilder private func part(_ p: HomePart) -> some View {
        switch p {
        case .current:
            if !others.isEmpty {
                row(tr("También en curso")) {
                    ForEach(others) { b in
                        NavigationLink(value: b) { VStack(spacing: 8) { Cover(book: b); Meter(value: progress(b)).frame(width: 104) } }.bookMenu(b).accessibilityValue(Format.percent(progress(b)))
                    }
                }
            }
        case .goal: if home != nil { goalCard }
        case .wished:
            if !model.wished.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    NavigationLink(value: Room.wished) { heading(tr("Quiero leer"), more: true) }
                    covers { ForEach(model.wished.prefix(15)) { b in NavigationLink(value: b) { Cover(book: b) }.bookMenu(b) } }
                }
            }
        case .ideas: ideasRow
        case .forgotten:
            if !forgotten.isEmpty {
                row(tr("Los dejaste a medias")) {
                    ForEach(forgotten) { b in
                        NavigationLink(value: b) {
                            VStack(alignment: .leading, spacing: 8) {
                                Cover(book: b)
                                Meter(value: progress(b)).frame(width: 104)
                                if let at = b.readAt { Text(Date(timeIntervalSince1970: at / 1000).formatted(.relative(presentation: .numeric).locale(Language.locale))).font(.caption).foregroundStyle(Color.quiet).lineLimit(2).frame(width: 104, alignment: .leading) }
                            }
                        }.bookMenu(b)
                    }
                }
            }
        case .surprise:
            if home != nil {
                Button { surprise() } label: { Label(choosing ? tr("Buscando…") : tr("Sorpréndeme con un libro"), systemImage: "shuffle").frame(maxWidth: .infinity) }
                    .buttonStyle(Filled(secondary: true)).disabled(choosing)
            }
        case .quote: QuoteOfTheDay()
        case .mine: NewsOfMine(books: home?.recentlyAdded ?? [])
        case .new:
            if let new = home?.recentlyAdded, !new.isEmpty {
                row(tr("Recién llegados")) { ForEach(new) { b in NavigationLink(value: b) { Cover(book: b) }.bookMenu(b) } }
            }
        }
    }

    // MARK: Parts

    @ViewBuilder private var ways: some View {
        NavigationLink(value: Room.notices) { Label(tr("Avisos"), systemImage: notifier.box.unread > 0 ? "bell.badge" : "bell") }.accessibilityLabel(notifier.box.unread > 0 ? tr("Avisos, \(notifier.box.unread) sin leer") : tr("Avisos"))
        NavigationLink(value: Room.notebook) { Label(tr("Tus subrayados"), systemImage: "highlighter") }
        Button { model.account = true } label: { Label(tr("Tu cuenta"), systemImage: "person.crop.circle") }
    }

    private var placeholder: some View {
        VStack(alignment: .leading, spacing: 26) { Ghost(height: 206); Ghost(height: 96); GhostRow() }
            .accessibilityElement(children: .ignore).accessibilityLabel(tr("Cargando"))
    }

    private var empty: some View {
        Blank(icon: "book", title: tr("Aún no has empezado ningún libro"), text: tr("Elige uno en la Biblioteca.")) {
            Button(tr("Ver la Biblioteca")) { model.tab = .library }.buttonStyle(Filled(secondary: true)).padding(.top, 6)
        }
    }

    private var hints: some View {
        VStack(alignment: .leading, spacing: 12) {
            hint("hand.tap", tr("Al leer, toca dos veces la página para ver los ajustes, el índice y la búsqueda."))
            hint("highlighter", tr("Mantén el dedo sobre una palabra para subrayar o añadir una nota."))
            hint("book.closed", tr("Mantén el dedo sobre una portada para descargarla o guardarla en Quiero leer."))
            Button(tr("Entendido")) { withAnimation { hintsSeen = true } }.font(.subheadline.weight(.semibold)).frame(minHeight: 36)
        }
        .card()
    }
    private func hint(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).foregroundStyle(Color.leaf).frame(width: 24).accessibilityHidden(true)
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func hero(_ b: Book) -> some View {
        // With very large letters the words need the whole width.
        let layout: AnyLayout = letters.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18)) : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
        return layout {
            NavigationLink(value: b) { Cover(book: b, width: wide == .regular ? 150 : 116) }.bookMenu(b)
            VStack(alignment: .leading, spacing: 6) {
                Text(b.title).font(.title(.title3)).lineLimit(3)
                Text(b.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Color.quiet).lineLimit(2)
                Spacer(minLength: 6)
                HStack(spacing: 10) { Meter(value: progress(b)); Text(Format.percent(progress(b))).font(.footnote).monospacedDigit().foregroundStyle(Color.quiet) }
                Button { model.read(b) } label: { Label(tr("Continuar"), systemImage: "book.fill") }.buttonStyle(Filled()).padding(.top, 6)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .card()
        .frame(maxWidth: 680, alignment: .leading)
    }

    private var today: Int { week.last?.seconds ?? 0 }

    private var goalCard: some View {
        let reached = today >= goal * 60
        return Menu {
            Picker(tr("Meta diaria"), selection: $goal) { ForEach([10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { Text(tr("\($0) minutos al día")).tag($0) } }
        } label: {
            goalLayout {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if reached { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.leaf) }
                        Text(reached ? tr("Meta de hoy cumplida") : tr("Hoy en este dispositivo")).foregroundStyle(Color.ink)
                    }
                    .font(.subheadline.weight(.medium))
                    Text(tr("\(today / 60) de \(goal) minutos")).font(.footnote).foregroundStyle(Color.quiet)
                    if streak > 0 { Text(streakText).font(.footnote).foregroundStyle(Color.quiet) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                WeekChart(days: week, goal: goal * 60).frame(width: 128, height: 58)
            }
            .card()
        }
        .frame(maxWidth: 680, alignment: .leading)
        .accessibilityLabel(goalSpoken)
        .accessibilityHint(tr("Cambia la meta"))
    }
    private var goalLayout: AnyLayout {
        letters.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .center, spacing: 18))
    }
    private var goalSpoken: String {
        let now = tr("Meta diaria: \(today / 60) de \(goal) minutos")
        return streak > 0 ? now + ". " + streakText : now
    }
    private var streakText: String { streak == 1 ? tr("1 día cumplido") : tr("\(streak) días seguidos") }

    @ViewBuilder private var ideasRow: some View {
        if !ideas.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    heading(tr("Para ti"), more: false)
                    Spacer()
                    Button { Task { await think(again: true) } } label: { Image(systemName: "arrow.clockwise").foregroundStyle(Color.quiet).frame(width: 44, height: 32).contentShape(Rectangle()) }
                        .disabled(thinking).opacity(thinking ? 0.4 : 1).accessibilityLabel(tr("Otras sugerencias"))
                }
                covers {
                    ForEach(ideas) { i in
                        NavigationLink(value: i.book) {
                            VStack(alignment: .leading, spacing: 8) {
                                Cover(book: i.book, width: 120)
                                Text(i.reason).font(.caption).foregroundStyle(Color.quiet).lineLimit(2).multilineTextAlignment(.leading).frame(width: 120, alignment: .leading)
                            }
                        }
                        .bookMenu(i.book) { dismiss(i) }
                    }
                }
            }
        } else if thinking {
            VStack(alignment: .leading, spacing: 12) { heading(tr("Para ti"), more: false); GhostRow(width: 120) }
        }
    }

    private func heading(_ title: String, more: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.headline).foregroundStyle(Color.ink)
            if more { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet).accessibilityHidden(true) }
        }
        .accessibilityAddTraits(.isHeader)
    }
    private func covers(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView(.horizontal, showsIndicators: false) { LazyHStack(alignment: .top, spacing: 16) { content() }.padding(.horizontal, 20).padding(.bottom, 14) }
            .padding(.horizontal, -20)
    }
    private func row(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) { heading(title, more: false); covers(content) }
    }

    // MARK: Loading

    /// Coming back from a book's page is no reason to ask for everything again.
    private func loadIfNeeded() async {
        if let seen, seen.changes == model.changes, Date().timeIntervalSince(seen.at) < 300, home != nil, problem.isEmpty { await loadTime(); await think(again: false); return }
        await load()
    }

    private func loadTime() async {
        guard let store = model.store else { return }
        let day = Day.today()
        week = await store.dailySeconds(last: 7, until: day)
        streak = await store.goalStreak(minutes: goal, today: day)
        let waiting = await store.unsentProgress()
        var last: Book?
        if let b = model.lastBook, waiting[b.id] != nil, let p = await store.position(b.id), !p.finished, !p.location.isEmpty { last = b }
        var ended: Set<String> = []
        for b in home?.continueReading ?? [] where waiting[b.id] != nil { if await store.position(b.id)?.finished == true { ended.insert(b.id) } }
        unsent = waiting; pending = last; gone = ended
    }

    private func load() async {
        guard let api = model.api else { return }
        let changes = model.changes
        // What was there last time, while the news arrive.
        if home == nil { home = try? JSONDecoder().decode(Home.self, from: Data(contentsOf: model.file("inicio"))) }
        await loadTime()
        if ideas.isEmpty, let old = try? JSONDecoder().decode(Ideas.self, from: Data(contentsOf: model.file("ideas"))) { ideas = old.list; ideasFor = old.key }
        do {
            let h = try await api.home()
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { home = h; problem = "" }
            seen = (changes, Date())
            await findForgotten(api)
            try? JSONEncoder().encode(h).write(to: model.file("inicio"), options: .atomic)
            await think(again: false)
        } catch is CancellationError {} catch let e as URLError where e.code == .cancelled {} catch {
            problem = model.message(error)
        }
    }

    private func findForgotten(_ api: API) async {
        guard parts.contains(.forgotten) else { return }
        var q = Query(); q.status = .inProgress
        guard let all = try? await everything(q, upTo: 300, books: { try await api.books($0, page: $1) }) else { return }
        // Read here and not sent yet is not forgotten.
        forgotten = Array(Forgotten.find(in: all).filter { unsent[$0.id] == nil && $0.id != pending?.id }.prefix(12))
    }

    /// Suggestions cost the server a good few questions: they are asked for once a day, or when what is being read changes.
    private func think(again: Bool) async {
        guard parts.contains(.ideas), let api = model.api, let store = model.store, !thinking else { return }
        if again { turn += 1 }
        let day = turn == 0 ? Day.today() : "\(Day.today())-\(turn)"
        let tastes = await store.tastes()
        // Bit by bit: all at once is too much for the compiler.
        let reading: String = (home?.continueReading ?? []).map(\.id).sorted().joined(separator: ",")
        let ups: String = tastes.liked.map(\.id).joined(separator: ","), downs: String = tastes.disliked.map(\.id).joined(separator: ",")
        let key: String = "\(day)\(reading)+\(ups)-\(downs)/\(model.tastesChanged)"
        guard again || key != ideasFor else { return }
        thinking = true
        defer { thinking = false }
        do {
            let hidden = await store.hiddenSuggestions()
            let list = try await api.suggestions(day: day, hidden: hidden, tastes: tastes)
            guard !Task.isCancelled else { return } // half of the answers
            withAnimation(.easeOut(duration: 0.2)) { ideas = list }
            ideasFor = key
            keepIdeas()
            if again { Haptic.tap() }
        } catch { if again, !Task.isCancelled { model.say(model.message(error)) } }
    }
    private func keepIdeas() { try? JSONEncoder().encode(Ideas(key: ideasFor, list: ideas)).write(to: model.file("ideas"), options: .atomic) }

    private func dismiss(_ s: Suggestion) {
        withAnimation(.easeOut(duration: 0.2)) { ideas.removeAll { $0.id == s.id } }
        keepIdeas()
        Haptic.tap()
        model.say(tr("No se volverá a sugerir"))
        Task { [store = model.store] in await store?.hideSuggestion(s.id) }
    }

    private func surprise() {
        choosing = true
        Task {
            defer { choosing = false }
            do {
                if let b = try await model.api?.surprise() { model.go(b, in: .reading) } else { model.say(tr("Ya has empezado todos los libros")) }
            } catch { model.say(model.message(error)) }
        }
    }
}

/// The last seven days as bars, with a line where the goal is.
private struct WeekChart: View {
    let days: [DayAmount]
    let goal: Int

    private func initial(_ day: String) -> String {
        let p = day.split(separator: "-").compactMap { Int($0) }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard p.count == 3, let d = c.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return "" }
        return LeerCore.Format.weekdays[(c.component(.weekday, from: d) + 5) % 7]
    }

    var body: some View {
        let top = Double(max(goal * 5 / 4, days.map(\.seconds).max() ?? 0, 1))
        VStack(spacing: 4) {
            GeometryReader { g in
                let line: CGFloat = g.size.height * CGFloat(1 - Double(goal) / top)
                ZStack(alignment: .topLeading) {
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(days, id: \.day) { d in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(d.seconds >= goal ? Color.leaf : Color.leaf.opacity(0.35))
                                .frame(maxWidth: .infinity)
                                .frame(height: max(3, g.size.height * CGFloat(Double(d.seconds) / top)))
                        }
                    }
                    .frame(height: g.size.height, alignment: .bottom)
                    Path { p in p.move(to: CGPoint(x: 0, y: line)); p.addLine(to: CGPoint(x: g.size.width, y: line)) }
                        .stroke(Color.quiet.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
            }
            HStack(spacing: 6) { ForEach(days, id: \.day) { d in Text(initial(d.day)).font(.system(size: 10)).foregroundStyle(Color.quiet).frame(maxWidth: .infinity) } }
        }
        .accessibilityHidden(true)
    }
}

/// What the first screen shows, and in what order.
struct ArrangeHome: View {
    @Binding var saved: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let now = Arrangement(saved, all: HomePart.ids)
        NavigationStack {
            List {
                Section {
                    ForEach(now.parts) { p in
                        let shown = Binding<Bool>(get: { p.shown }, set: { set(p.id, $0) })
                        Toggle(HomePart(rawValue: p.id)?.name ?? p.id, isOn: shown).tint(Color.leaf)
                    }
                    .onMove { from, to in
                        var a = now
                        a.parts.move(fromOffsets: from, toOffset: to)
                        saved = a.saved
                    }
                } footer: { Text(tr("Arrastra las líneas de la derecha para cambiar el orden. El libro que estás leyendo va siempre arriba.")) }
            }
            .environment(\.editMode, .constant(EditMode.active))
            .navigationTitle(tr("Pantalla de inicio")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Como al principio")) { saved = "" }.disabled(saved.isEmpty) }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Listo")) { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .tint(Color.ink)
    }
    private func set(_ id: String, _ on: Bool) {
        var a = Arrangement(saved, all: HomePart.ids)
        if let i = a.parts.firstIndex(where: { $0.id == id }) { a.parts[i].shown = on }
        saved = a.saved
    }
}

/// The whole wish list.
struct WishedView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            ForEach(model.wished) { b in
                NavigationLink(value: b) { BookLine(book: b) }.bookMenu(b).listRowBackground(Color.surface)
                    .swipeActions { Button(tr("Quitar"), role: .destructive) { model.wish(b, false) } }
            }
        }
        .scrollContentBackground(.hidden).background(Color.page)
        .overlay {
            if model.wished.isEmpty { Blank(icon: "bookmark", title: tr("No hay nada en Quiero leer"), text: tr("Guarda aquí los libros que te llamen la atención: desde su ficha, o manteniendo el dedo sobre la portada.")) }
        }
        .navigationTitle(tr("Quiero leer"))
    }
}

/// A book in a list, with its cover at the side.
struct BookLine: View {
    let book: Book
    var detail = ""
    var body: some View {
        HStack(spacing: 14) {
            Cover(book: book, width: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(book.title).font(.callout.weight(.medium)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                Text(book.authors.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet).lineLimit(1)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(Color.quiet) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}

/// Something underlined some time ago, to come across it again.
private struct QuoteOfTheDay: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var mark: Mark?
    @State private var book: Book?
    @State private var turn = 0
    @State private var picture: Image?

    var body: some View {
        VStack(spacing: 0) {
            if let mark, let book {
                VStack(alignment: .leading, spacing: 10) {
                    Button { model.read(book, at: mark.location) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("«\((mark.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines))»").font(.system(.body, design: .serif)).lineSpacing(4).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                            Text(([book.title] + book.authors.prefix(1)).joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet).multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint(tr("Abre el libro por aquí"))
                    HStack(spacing: 4) {
                        Button { turn += 1; Haptic.tap() } label: { Image(systemName: "arrow.clockwise").frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel(tr("Otra frase"))
                        if let picture { ShareLink(item: picture, preview: SharePreview(book.title, image: picture)) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) }.accessibilityLabel(tr("Compartir la frase")) }
                    }
                    .buttonStyle(.plain).foregroundStyle(Color.quiet).padding(.leading, -12).padding(.bottom, -8)
                }
                .card().frame(maxWidth: 680, alignment: .leading)
            }
        }
        .task(id: "\(model.changes)-\(turn)") {
            let all = await model.store?.highlights() ?? []
            guard let m = Quote.ofTheDay(all, day: Day.today(), after: turn), let b = await model.book(m.bookId) else { if !Task.isCancelled, all.isEmpty { mark = nil }; return }
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { mark = m; book = b }
            picture = QuoteCard.picture(text: m.text ?? "", book: b, dark: scheme == .dark)
        }
    }
}

/// Among the latest arrivals, those by someone this person likes.
private struct NewsOfMine: View {
    let books: [Book]
    @EnvironmentObject private var model: AppModel
    @State private var shown: [Book] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !shown.isEmpty {
                Text(tr("Novedades de tus autores")).font(.headline).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 16) { ForEach(shown) { b in NavigationLink(value: b) { Cover(book: b) }.buttonStyle(.plain).bookMenu(b) } }.padding(.bottom, 10)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: "\(model.tastesChanged)-\(model.changes)-\(books.map(\.id))") {
            let t = await model.store?.tastes() ?? Tastes(), hidden = await model.store?.hiddenSuggestions() ?? []
            let mine = Set(t.liked.flatMap(\.authors) + (t.likings?.authors ?? []))
            shown = books.filter { b in !mine.isDisjoint(with: b.authors) && !hidden.contains(b.id) && b.finished != true && (b.progress ?? 0) == 0 }
        }
    }
}
