import LeerCore
import SwiftUI

/// The parts of the first screen that can be moved or hidden.
enum HomePart: String, CaseIterable {
    case current = "curso", goal = "meta", wished = "quiero", series = "series", ideas = "parati", forgotten = "olvidados", surprise = "sorpresa", quote = "frase", mine = "tus-autores", new = "recientes"
    var name: String {
        switch self {
        case .current: return tr("También en curso")
        case .goal: return tr("Meta diaria")
        case .wished: return tr("Quiero leer")
        case .series: return tr("Sigue tus series")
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
    @State private var asked = 0
    @State private var forgotten: [Book] = []
    /// What had changed when the forgotten ones were last looked for.
    @State private var forgottenAt = -1
    @State private var sequels: [Book] = []
    /// How long the first book will still take, and which one that was.
    @State private var forecast: (book: String, left: Forecast)?
    @State private var plan: (book: String, plan: Plan)?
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
    /// With room for both, the goal goes beside the book.
    private var beside: Bool { wide == .regular && !letters.isAccessibilitySize && home != nil && !current.isEmpty && parts.contains(.goal) }
    /// Between one block and the next. Each brings its own, so that one with nothing to show leaves no hole.
    fileprivate static let gap: CGFloat = 26

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Group { top }.padding(.bottom, Self.gap)
                ForEach(parts, id: \.self) { p in part(p) }
                if home != nil {
                    Button { arranging = true } label: { Label(tr("Elegir qué sale aquí"), systemImage: "slider.horizontal.3").frame(maxWidth: .infinity) }.buttonStyle(.quiet)
                }
            }
            .buttonStyle(.plain).padding(.vertical, 12).padding(.horizontal, 20)
        }
        .background(Color.page)
        .navigationTitle(tr("Leyendo"))
        .toolbar {
            // On an iPad they have room to say what they are.
            ToolbarItemGroup(placement: .navigationBarTrailing) { if wide == .regular { ways.labelStyle(.titleAndIcon) } else { ways } }
        }
        .sheet(isPresented: $arranging) { ArrangeHome(saved: $saved) }
        .refreshable { await load(again: true) }
        .whenBack(!problem.isEmpty) { await load() }
        .task(id: model.changes) { await loadIfNeeded() }
        .onChange(of: goal) { _ in Task { await loadTime() } }
        // A part just put back has nothing in it yet.
        .onChange(of: saved) { _ in if home != nil { Task { await loadRest(again: false) } } }
    }

    @ViewBuilder private var top: some View {
        if !problem.isEmpty { Trouble(text: problem) { await load() } }
        if home == nil && pending == nil && problem.isEmpty { placeholder }
        if let first = current.first {
            if beside { HStack(alignment: .top, spacing: 16) { hero(first); goalCard(tall: true).frame(width: 280) }.fixedSize(horizontal: false, vertical: true) } else { hero(first) }
        }
        if home != nil, current.isEmpty { empty }
        if !hintsSeen, home != nil { hints }
    }

    @ViewBuilder private func part(_ p: HomePart) -> some View {
        // These two only know by themselves whether they have anything to show.
        if p == .quote { QuoteOfTheDay() } else if p == .mine { NewsOfMine(books: home?.recentlyAdded ?? []) } else { Group { block(p) }.padding(.bottom, Self.gap) }
    }
    @ViewBuilder private func block(_ p: HomePart) -> some View {
        switch p {
        case .current: if !others.isEmpty { row(tr("También en curso")) { shelf(others, meter: true) } }
        case .goal: if home != nil, !beside { goalCard(tall: false) }
        case .wished: if !model.wished.isEmpty { row(tr("Quiero leer"), to: .wished) { shelf(Array(model.wished.prefix(15))) } }
        case .series: if !sequels.isEmpty { row(tr("Sigue tus series"), to: .auto(.sequels)) { shelf(sequels, note: { $0.series ?? "" }, notForMe: leaveOut) } }
        case .ideas: ideasRow
        case .forgotten: if !forgotten.isEmpty { row(tr("Los dejaste a medias")) { shelf(forgotten, meter: true, note: Self.since) } }
        case .surprise:
            if home != nil {
                Act(text: tr("Sorpréndeme con un libro"), icon: "shuffle", kind: .second, wide: true, state: choosing ? .going : .nothing) { surprise() }
            }
        case .quote, .mine: EmptyView()
        case .new:
            if let new = home?.recentlyAdded, !new.isEmpty { row(tr("Recién llegados")) { shelf(new) } }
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
            Button(tr("Ver la Biblioteca")) { model.tab = .library }.buttonStyle(.main).padding(.top, 6)
        }
    }

    private var hints: some View {
        VStack(alignment: .leading, spacing: 8) {
            Beside {
                hint("hand.tap", tr("Al leer, toca dos veces la página para ver los ajustes, el índice y la búsqueda."))
                hint("highlighter", tr("Mantén el dedo sobre una palabra para subrayar o añadir una nota."))
                hint("book.closed", tr("Mantén el dedo sobre una portada para descargarla o guardarla en Quiero leer."))
            }
            Button(tr("Entendido")) { withAnimation(.easeOut(duration: 0.25)) { hintsSeen = true } }.buttonStyle(.quiet).padding(.bottom, -8)
        }
        .card()
    }
    private func hint(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).foregroundStyle(Color.leaf).frame(width: 24).accessibilityHidden(true)
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hero(_ b: Book) -> some View {
        // With very large letters the words need the whole width.
        let layout: AnyLayout = letters.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18)) : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
        return layout {
            NavigationLink(value: b) { Cover(book: b, width: wide == .regular ? 150 : 116) }.buttonStyle(Pressed()).bookMenu(b)
            VStack(alignment: .leading, spacing: 6) {
                Text(b.title).font(.title(wide == .regular ? .title : .title3)).lineLimit(3)
                Text(b.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Color.quiet).lineLimit(2)
                Spacer(minLength: 6)
                HStack(spacing: 10) { Meter(value: progress(b)); Text(Format.percent(progress(b))).font(.footnote).monospacedDigit().foregroundStyle(Color.quiet).rolls(on: progress(b)) }
                if let f = forecast, f.book == b.id { Text(f.left.time).font(.footnote).foregroundStyle(Color.quiet) }
                if let p = plan, p.book == b.id, let goal = Goal(p.plan, progress: progress(b)) { Text(goal.text).font(.footnote.weight(.semibold)).foregroundStyle(Color.leaf) }
                Button { model.read(b) } label: { Label(tr("Continuar"), systemImage: "book.fill") }.buttonStyle(.main).padding(.top, 6)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .card()
    }

    private var today: Int { week.last?.seconds ?? 0 }

    private func goalCard(tall: Bool) -> some View {
        let reached = today >= goal * 60
        let column = tall || letters.isAccessibilitySize
        let layout: AnyLayout = column ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .center, spacing: 18))
        return Menu {
            Picker(tr("Meta diaria"), selection: $goal) { ForEach([10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { Text(tr("\($0) minutos al día")).tag($0) } }
        } label: {
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if reached { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.leaf) }
                        Text(reached ? tr("Meta de hoy cumplida") : tr("Hoy en este dispositivo")).foregroundStyle(Color.ink)
                    }
                    .font(.subheadline.weight(.medium))
                    Text(tr("\(today / 60) de \(goal) minutos")).font(.footnote).foregroundStyle(Color.quiet).rolls(on: [today / 60, goal])
                    if streak > 0 { Text(streakText).font(.footnote).foregroundStyle(Color.quiet) }
                }
                .multilineTextAlignment(.leading)
                if tall { WeekChart(days: week, goal: goal * 60).frame(minHeight: 92, maxHeight: .infinity) }
                else { Spacer(minLength: 0); WeekChart(days: week, goal: goal * 60).frame(maxWidth: column ? .infinity : 150).frame(height: column ? 92 : 62) }
            }
            .contentShape(Rectangle())
        }
        // As tall as the book beside it, wherever the menu decides to end.
        .frame(maxHeight: tall ? .infinity : nil, alignment: .top)
        .card()
        .accessibilityLabel(goalSpoken)
        .accessibilityHint(tr("Cambia la meta"))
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
                    Button { Task { await think(again: true) } } label: { Label(tr("Otras sugerencias"), systemImage: "arrow.clockwise") }
                        .buttonStyle(.icon).disabled(thinking).padding(.vertical, -10).padding(.trailing, -10)
                }
                shelf(ideas.map(\.book), cover: 120, note: { b in ideas.first { $0.book.id == b.id }?.reason ?? "" }) { b in if let i = ideas.first(where: { $0.book.id == b.id }) { dismiss(i) } }
            }
        } else if thinking {
            VStack(alignment: .leading, spacing: 12) { heading(tr("Para ti"), more: false); GhostRow(width: 120) }
        }
    }

    private func heading(_ title: String, more: Bool) -> some View { Heading(title: title, more: more) }
    private static func since(_ b: Book) -> String {
        b.readAt.map { Date(timeIntervalSince1970: $0 / 1000).formatted(.relative(presentation: .numeric).locale(Language.locale)) } ?? ""
    }
    private func row(_ title: String, to room: Room? = nil, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let room { NavigationLink(value: room) { heading(title, more: true) }.buttonStyle(Pressed()) } else { heading(title, more: false) }
            content()
        }
    }
    /// Covers to go through sideways. A handful of them on an iPad would leave the row empty: there each one says what it is beside its cover.
    @ViewBuilder private func shelf(_ list: [Book], cover: CGFloat = 104, meter: Bool = false, note: @escaping (Book) -> String = { _ in "" }, notForMe: ((Book) -> Void)? = nil) -> some View {
        if wide == .regular, list.count <= 4, !letters.isAccessibilitySize {
            let columns = list.count == 1 ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 300), spacing: 14)]
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(list) { b in
                    NavigationLink(value: b) { HomeTile(book: b, note: note(b), progress: meter ? progress(b) : nil) }
                        .buttonStyle(Pressed()).bookMenu(b, notForMe: notForMe.map { f in { f(b) } })
                }
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(list) { b in
                        NavigationLink(value: b) {
                            VStack(alignment: .leading, spacing: 8) {
                                Cover(book: b, width: cover)
                                if meter { Meter(value: progress(b)).frame(width: cover) }
                                if !note(b).isEmpty { Text(note(b)).font(.caption).foregroundStyle(Color.quiet).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading).frame(width: cover, alignment: .leading) }
                            }
                        }
                        .buttonStyle(Pressed()).bookMenu(b, notForMe: notForMe.map { f in { f(b) } })
                        .accessibilityValue(meter ? Format.percent(progress(b)) : "")
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 14)
            }
            .padding(.horizontal, -20)
        }
    }

    // MARK: Loading

    /// Coming back from a book's page is no reason to ask for everything again.
    private func loadIfNeeded() async {
        if let seen, seen.changes == model.changes, Date().timeIntervalSince(seen.at) < 300, home != nil, problem.isEmpty { await loadTime(); await loadRest(again: false); return }
        await load()
    }
    /// The first thing is what costs least to answer; looking through all the books begun goes last. What was left half done when the
    /// person went to another screen is taken up again on coming back.
    private func loadRest(again: Bool) async {
        if again { forgottenAt = -1 }
        await think(again: false)
        await followSeries(again: again)
        await findForgotten()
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
        await foresee()
    }
    private func foresee() async {
        if let b = current.first, let p = await model.store?.plan(b.id) { plan = (b.id, p) } else { plan = nil }
        guard let b = current.first, let store = model.store, let seconds = BookClock.load(user: model.user?.id ?? 0, book: b.id)?.total else { forecast = nil; return }
        forecast = Forecast(progress: progress(b), seconds: Double(seconds), lately: await store.dailySeconds(last: 7, until: Day.today()), today: Day.today()).map { (b.id, $0) }
    }

    private func load(again: Bool = false) async {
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
            // At once: a moment later someone else may have signed in, and the file would be theirs.
            Scribe.shared.write(to: model.file("inicio")) { try? JSONEncoder().encode(h) }
            await loadTime()
            await loadRest(again: again)
        } catch is CancellationError {} catch let e as URLError where e.code == .cancelled {} catch {
            problem = model.message(error)
        }
    }

    private func findForgotten() async {
        let now = model.changes
        guard parts.contains(.forgotten), forgottenAt != now, let all = try? await model.begun(), !Task.isCancelled else { return }
        forgotten = Array(Forgotten.find(in: all).filter { $0.id != pending?.id }.prefix(12))
        forgottenAt = now
    }
    private func followSeries(again: Bool) async {
        guard parts.contains(.series), let found = try? await model.sequels(again: again), !Task.isCancelled, found != sequels else { return }
        withAnimation(.easeOut(duration: 0.2)) { sequels = found }
    }
    private func leaveOut(_ b: Book) {
        withAnimation(.easeOut(duration: 0.2)) { sequels.removeAll { $0.id == b.id } }
        model.leaveOut(b)
    }

    /// Suggestions cost the server a good few questions: they are asked for once a day, or when what is being read changes.
    private func think(again: Bool) async {
        guard parts.contains(.ideas), let api = model.api, let store = model.store else { return }
        if again { turn += 1 }
        let day = turn == 0 ? Day.today() : "\(Day.today())-\(turn)"
        let tastes = await store.tastes()
        // Bit by bit: all at once is too much for the compiler.
        let reading: String = (home?.continueReading ?? []).map(\.id).sorted().joined(separator: ",")
        let ups: String = tastes.liked.map(\.id).joined(separator: ","), downs: String = tastes.disliked.map(\.id).joined(separator: ",")
        let key: String = "\(day)\(reading)+\(ups)-\(downs)/\(model.tastesChanged)/\(Language.code)" // the reasons are written in it
        guard again || key != ideasFor else { return }
        // One that was left half way may still be ending: it has no say in this one.
        asked += 1
        let mine = asked
        thinking = true
        defer { if mine == asked { thinking = false } }
        do {
            let hidden = await store.hiddenSuggestions()
            let list = try await api.suggestions(day: day, hidden: hidden, tastes: tastes)
            guard !Task.isCancelled, mine == asked else { return } // half of the answers
            withAnimation(.easeOut(duration: 0.2)) { ideas = list }
            ideasFor = key
            keepIdeas()
            if again { Haptic.tap() }
        } catch { if again, !Task.isCancelled { model.say(model.message(error)) } }
    }
    private func keepIdeas() { let now = Ideas(key: ideasFor, list: ideas); Scribe.shared.write(to: model.file("ideas")) { try? JSONEncoder().encode(now) } }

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
                                .fill(d.seconds == 0 ? Color.soft : d.seconds >= goal ? Color.leaf : Color.leaf.opacity(0.45))
                                .frame(maxWidth: .infinity)
                                .frame(height: max(3, g.size.height * CGFloat(Double(d.seconds) / top)))
                        }
                    }
                    .frame(height: g.size.height, alignment: .bottom).springs(on: goal).springs(on: days.map(\.seconds))
                    Path { p in p.move(to: CGPoint(x: 0, y: line)); p.addLine(to: CGPoint(x: g.size.width, y: line)) }
                        .stroke(Color.quiet.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
            }
            HStack(spacing: 6) { ForEach(days, id: \.day) { d in Text(initial(d.day)).font(.caption2).dynamicTypeSize(...DynamicTypeSize.xxLarge).foregroundStyle(d.day == days.last?.day ? Color.ink : Color.quiet).frame(maxWidth: .infinity) } }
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
            PageList {
                Section {
                    ForEach(now.parts) { p in
                        let shown = Binding<Bool>(get: { p.shown }, set: { set(p.id, $0) })
                        Toggle(HomePart(rawValue: p.id)?.name ?? p.id, isOn: shown).tint(Color.leaf).toggleStyle(.switch) // the one that surely answers while the lines can be dragged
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

/// A book in a block of its own, with room for what it is and how far along.
private struct HomeTile: View {
    let book: Book
    var note = ""
    var progress: Double?
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Cover(book: book, width: 76).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(book.title).font(.title(.headline)).lineLimit(2)
                Text(book.authors.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet).lineLimit(1)
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(Color.quiet).lineLimit(2) }
                Spacer(minLength: 0)
                if let progress { HStack(spacing: 10) { Meter(value: progress); Text(Format.percent(progress)).font(.caption).monospacedDigit().foregroundStyle(Color.quiet) } }
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .card(tall: true)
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
                // The lines of a sentence are easier to follow when they are not as long as an iPad.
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
                        Button { turn += 1; Haptic.tap() } label: { Label(tr("Otra frase"), systemImage: "arrow.clockwise") }
                        if let picture { ShareLink(item: picture, preview: SharePreview(book.title, image: picture)) { Label(tr("Compartir la frase"), systemImage: "square.and.arrow.up") } }
                    }
                    .buttonStyle(.icon).padding(.leading, -12).padding(.bottom, -8)
                }
                .frame(maxWidth: 640, alignment: .leading).card().padding(.bottom, HomeView.gap)
            }
        }
        .task(id: "\(model.changes)-\(turn)") {
            guard let m = await model.store?.quote(day: Day.today(), after: turn) else { if !Task.isCancelled { mark = nil }; return }
            guard let b = await model.book(m.bookId) else { return }
            guard !Task.isCancelled else { return }
            if m.id != mark?.id || m.text != mark?.text { picture = nil }
            withAnimation(.easeOut(duration: 0.2)) { mark = m; book = b }
        }
        // Drawn apart: only when the words or the light change.
        .task(id: "\(mark?.id ?? "")-\(mark?.text ?? "")-\(scheme == .dark)") {
            if let mark, let book { picture = QuoteCard.picture(text: mark.text ?? "", book: book, dark: scheme == .dark) }
        }
    }
}

/// Among the latest arrivals, those by someone this person likes.
private struct NewsOfMine: View {
    let books: [Book]
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var wide
    @State private var shown: [Book] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !shown.isEmpty {
                Heading(title: tr("Novedades de tus autores")).padding(.bottom, 12)
                if wide == .regular, shown.count <= 4 {
                    LazyVGrid(columns: shown.count == 1 ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 300), spacing: 14)], spacing: 14) {
                        ForEach(shown) { b in NavigationLink(value: b) { HomeTile(book: b) }.buttonStyle(Pressed()).bookMenu(b) }
                    }
                    .padding(.bottom, HomeView.gap)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 16) { ForEach(shown) { b in NavigationLink(value: b) { Cover(book: b) }.buttonStyle(Pressed()).bookMenu(b) } }.padding(.horizontal, 20).padding(.bottom, 14)
                    }
                    .padding(.horizontal, -20).padding(.bottom, HomeView.gap)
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
