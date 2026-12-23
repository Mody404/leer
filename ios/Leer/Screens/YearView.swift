import LeerCore
import SwiftUI
import UIKit

/// The challenge of the year and what was finished, month by month.
struct YearView: View {
    struct Month: Codable, Identifiable, Equatable { var id: Int; var books: [Book] }
    @EnvironmentObject private var model: AppModel
    @State private var year = Int(Day.today().prefix(4)) ?? 2027
    @State private var months: [Month] = []
    @State private var monthsOf = 0
    @State private var goal = 0
    @State private var problem = ""
    @State private var picture: Image?
    /// The year and the changes of what is on screen, once it is whole.
    @State private var seen = ""

    private static var names: [String] { [tr("Enero"), tr("Febrero"), tr("Marzo"), tr("Abril"), tr("Mayo"), tr("Junio"), tr("Julio"), tr("Agosto"), tr("Septiembre"), tr("Octubre"), tr("Noviembre"), tr("Diciembre")] }
    private var now: Int { Int(Day.today().prefix(4)) ?? year }
    private var ready: Bool { monthsOf == year }
    private var done: Int { ready ? months.reduce(0) { $0 + $1.books.count } : 0 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Button { year -= 1 } label: { Label(tr("Año anterior"), systemImage: "chevron.left") }
                    Spacer()
                    Text(String(year)).font(.title(.title2)).foregroundStyle(Color.ink).monospacedDigit().rolls(on: year)
                    Spacer()
                    Button { year += 1 } label: { Label(tr("Año siguiente"), systemImage: "chevron.right") }.disabled(year > now)
                }
                .buttonStyle(.icon)
                challenge
                if !problem.isEmpty { Trouble(text: problem) { await load() } }
                if ready { finished } else if problem.isEmpty { Ghost(width: 120, height: 24); GhostRow(width: 72); GhostRow(width: 72) }
            }
            .frame(maxWidth: 760).padding(20).frame(maxWidth: .infinity)
        }
        .background(Color.page)
        .navigationTitle(tr("Tu año en libros")).navigationBarTitleDisplayMode(.inline)
        .toolbar { if let picture, ready { ShareLink(item: picture, preview: SharePreview(tr("Mi \(String(year)) en libros"), image: picture)) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel(tr("Compartir el año")) } }
        .refreshable { await load() }
        .whenBack(!problem.isEmpty) { await load() }
        .task(id: "\(year)-\(model.changes)") { goal = model.goal(of: String(year)); if seen != "\(year)-\(model.changes)" { await load() } }
    }

    @ViewBuilder private var challenge: some View {
        let c = Challenge(year: String(year), goal: goal, done: done, today: Day.today())
        VStack(alignment: .leading, spacing: 12) {
            if goal > 0 {
                Text(goal == 1 ? tr("1 libro en \(String(year))") : tr("\(goal) libros en \(String(year))")).font(.title(.title3))
                if ready {
                    Meter(value: Double(done) / Double(goal))
                    HStack { Text(tr("\(done) de \(goal)")).monospacedDigit(); Spacer(); if year <= now { Text(c.text) } }.font(.subheadline).foregroundStyle(Color.quiet)
                }
                if year >= now {
                    Stepper(value: aim, in: 0...500) { Text(tr("Cambiar el reto")).font(.subheadline) }.accessibilityValue(tr("\(goal) libros"))
                }
            } else {
                Text(year >= now ? tr("¿Cuántos libros quieres leer en \(String(year))?") : tr("Ese año no te pusiste ningún reto")).font(.headline)
                if year >= now {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) { ForEach([6, 12, 24, 52], id: \.self) { n in Chip(text: String(n)) { aim.wrappedValue = n; Haptic.tap() }.accessibilityLabel(tr("\(n) libros")) } }
                    }
                    Text(tr("Se guarda solo en este dispositivo.")).font(.caption).foregroundStyle(Color.quiet)
                }
            }
        }
        .card()
    }
    private var aim: Binding<Int> { Binding<Int>(get: { goal }, set: { goal = $0; model.setGoal($0, of: String(year)) }) }

    @ViewBuilder private var finished: some View {
        let some = months.filter { !$0.books.isEmpty }.reversed()
        if some.isEmpty {
            Blank(icon: "books.vertical", title: year > now ? tr("Aún no ha empezado") : tr("Ningún libro terminado"), text: year > now ? "" : tr("Aquí verás los que termines, mes a mes."))
        }
        ForEach(Array(some)) { m in
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) { Text(Self.names[m.id - 1]).font(.title(.headline)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader); Spacer(); Text(m.books.count == 1 ? tr("1 libro") : tr("\(m.books.count) libros")).font(.footnote).foregroundStyle(Color.quiet) }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) { ForEach(m.books) { b in NavigationLink(value: b) { Cover(book: b, width: 72) }.buttonStyle(Pressed()).bookMenu(b) } }.padding(.horizontal, 20).padding(.bottom, 10)
                }
                .padding(.horizontal, -20)
            }
        }
    }

    // MARK: Loading

    private func load() async {
        guard let api = model.api else { return }
        let y = year, changes = model.changes, saved = model.file("anuario-\(y)")
        if monthsOf != y { picture = nil; problem = "" }
        if y > now { months = []; monthsOf = y; return }
        if monthsOf != y, let old = try? JSONDecoder().decode([Month].self, from: Data(contentsOf: saved)) { months = old; monthsOf = y }
        let last = y == now ? Int(Day.today().dropFirst(5).prefix(2)) ?? 12 : 12
        do {
            let all = try await withThrowingTaskGroup(of: Month.self) { group -> [Month] in
                for m in 1...last {
                    group.addTask { Month(id: m, books: try await api.recap(.month, date: String(format: "%04d-%02d-01", y, m)).booksFinished) }
                }
                var out: [Month] = []
                for try await m in group { out.append(m) }
                return out.sorted { $0.id < $1.id }
            }
            guard y == year, !Task.isCancelled else { return }
            months = all; monthsOf = y; problem = ""
            try? JSONEncoder().encode(all).write(to: saved, options: .atomic)
        } catch {
            guard y == year, !Task.isCancelled else { return }
            if monthsOf != y {
                // What this device saw being finished is better than nothing.
                let mine = await model.store?.finished(year: String(y)) ?? []
                guard y == year else { return }
                months = (1...12).map { m in Month(id: m, books: mine.filter { Int($0.day.dropFirst(5).prefix(2)) == m }.map(\.book)) }
                monthsOf = y
            }
            problem = error is URLError ? tr("Sin conexión: puede que falten libros.") : model.message(error)
        }
        let books = months.flatMap(\.books)
        guard !books.isEmpty else { picture = nil; if problem.isEmpty { seen = "\(y)-\(changes)" }; return }
        picture = await RecapPicture.make(title: tr("Mi \(String(y)) en libros"), lines: [books.count == 1 ? tr("1 libro terminado") : tr("\(books.count) libros terminados")], books: books)
        if !Task.isCancelled, problem.isEmpty { seen = "\(y)-\(changes)" }
    }
}

/// A recap as a picture to share.
struct RecapPicture: View {
    let title: String, lines: [String]
    let covers: [UIImage]
    let skin: Skin, dark: Bool

    private func c(_ p: Skin.Part) -> Color { Color(rgb: (dark ? skin.dark : skin.light)[p.rawValue]) }
    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text(title).font(.system(size: 40, weight: skin.heavy ? .black : .medium, design: skin.face.design)).foregroundStyle(c(.ink))
            VStack(alignment: .leading, spacing: 6) { ForEach(lines, id: \.self) { l in Text(l).font(.system(size: 24)).foregroundStyle(c(.quiet)) } }
            if !covers.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(0..<rows, id: \.self) { r in HStack(spacing: 14) { ForEach(row(r), id: \.self) { i in picture(covers[i]) } } }
                }
            }
            Capsule().fill(c(.leaf)).frame(width: 60, height: 5)
        }
        .padding(48).frame(width: 600, alignment: .leading).background(c(.page))
    }
    private var rows: Int { (covers.count + 3) / 4 }
    private func row(_ r: Int) -> [Int] { Array(r * 4..<min(covers.count, r * 4 + 4)) }
    private func picture(_ i: UIImage) -> some View {
        Image(uiImage: i).resizable().scaledToFill().frame(width: 115, height: 172).clipShape(RoundedRectangle(cornerRadius: skin.corners == .square ? 0 : 6))
    }

    @MainActor static func make(title: String, lines: [String], books: [Book]) async -> Image? {
        var covers: [UIImage] = []
        for b in books.prefix(24) where covers.count < 12 { if let i = await Covers.shared.cover(b.id, width: 240) { covers.append(i) } }
        if Task.isCancelled { return nil }
        let look = Appearance.shared
        let r = ImageRenderer(content: RecapPicture(title: title, lines: lines, covers: covers, skin: look.skin, dark: look.scheme == .dark))
        r.scale = 2
        return r.uiImage.map { Image(uiImage: $0) }
    }
}

/// What has been reached by reading. Only here, without a word anywhere else.
struct AchievementsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var all: [Achievement] = []
    @State private var problem = ""
    @State private var seen = -1

    var body: some View {
        List {
            if !problem.isEmpty { Trouble(text: problem) { await load() }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
            if all.isEmpty && problem.isEmpty { Section { ForEach(0..<8, id: \.self) { _ in Ghost(height: 40).padding(.vertical, 4) } }.listRowBackground(Color.surface) }
            if all.contains(where: \.done) { Section(tr("Conseguidos")) { ForEach(all.filter(\.done)) { a in row(a) } }.listRowBackground(Color.surface) }
            if all.contains(where: { !$0.done }) { Section(tr("Por llegar")) { ForEach(all.filter { !$0.done }) { a in row(a) } }.listRowBackground(Color.surface) }
        }
        .scrollContentBackground(.hidden).background(Color.page)
        .navigationTitle(tr("Logros")).navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .whenBack(!problem.isEmpty) { await load() }
        // It goes through every book finished and every year: once, unless something has changed.
        .task(id: model.changes) { if seen != model.changes { await load() } }
    }

    private func row(_ a: Achievement) -> some View {
        HStack(spacing: 14) {
            Image(systemName: a.done ? "rosette" : "circle.dotted").font(.title3).foregroundStyle(a.done ? Color.leaf : Color.quiet).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(a.name).font(.callout.weight(.medium)).foregroundStyle(Color.ink)
                Text(a.detail).font(.footnote).foregroundStyle(Color.quiet)
                if !a.done && a.have > 0 { HStack(spacing: 10) { Meter(value: Double(a.have) / Double(a.goal)); Text(tr("\(a.have) de \(a.goal)")).font(.caption).monospacedDigit().foregroundStyle(Color.quiet) } }
            }
        }
        .padding(.vertical, 4).accessibilityElement(children: .combine)
    }

    private func load() async {
        guard let api = model.api else { return }
        let saved = model.file("logros"), changes = model.changes
        if all.isEmpty { all = (try? JSONDecoder().decode([Achievement].self, from: Data(contentsOf: saved))) ?? [] }
        do {
            var q = Query(); q.status = .finished; q.sort = .added
            let done = try await everything(q, upTo: 2000) { q, page in try await api.books(q, page: page) }
            var days: [String] = [], seconds = 0.0, empty = 0
            // Year by year, back to before the first one with some reading.
            var year = Int(Day.today().prefix(4)) ?? 2027
            while empty < 2, year > 2015 {
                let r = try await api.recap(.year, date: "\(year)-12-31")
                days += r.daysRead; seconds += r.seconds
                empty = r.daysRead.isEmpty ? empty + 1 : 0
                year -= 1
            }
            guard !Task.isCancelled else { return }
            all = Achievement.all(finished: done, days: days, seconds: seconds); problem = ""; seen = changes
            try? JSONEncoder().encode(all).write(to: saved, options: .atomic)
        } catch { if !Task.isCancelled { problem = model.message(error) } }
    }
}
