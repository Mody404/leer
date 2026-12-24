import LeerCore
import SwiftUI

struct RecapView: View {
    @EnvironmentObject private var model: AppModel
    @State private var period = Period.week
    @State private var date = Day.today()
    @State private var recap: Recap?
    @State private var picture: Image?
    @State private var problem = ""
    @State private var noNetwork = false
    @State private var today = Day.today()
    /// The seconds read on this device each day of what is on screen.
    @State private var here: [String: Int] = [:]

    private var atPresent: Bool { date >= today || Day.isSame(period, date, today) }
    /// What is on screen is of the period asked for, and not of the one before while the answer arrives.
    private var current: Bool { recap.map { $0.period == period && $0.from <= date && date <= $0.to } ?? false }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Picker(tr("Periodo"), selection: $period) { Text(tr("Semana")).tag(Period.week); Text(tr("Mes")).tag(Period.month); Text(tr("Año")).tag(Period.year) }.pickerStyle(.segmented).frame(maxWidth: 480)
                HStack {
                    Button { date = Day.shift(period, date, -1) } label: { Label(tr("Periodo anterior"), systemImage: "chevron.left") }
                    Spacer()
                    if let r = recap, r.period == period { Text(Format.period(r.period, from: r.from, to: r.to)).font(.title(.headline)).foregroundStyle(Color.ink).multilineTextAlignment(.center) }
                    else if problem.isEmpty { Ghost(width: 130, height: 18) }
                    Spacer()
                    Button { date = min(Day.today(), Day.shift(period, date, 1)) } label: { Label(tr("Periodo siguiente"), systemImage: "chevron.right") }.disabled(atPresent)
                }
                .buttonStyle(.icon)
                if !problem.isEmpty, current { Trouble(text: problem) { await load() } }
                else if !problem.isEmpty {
                    Blank(icon: noNetwork ? "wifi.slash" : "exclamationmark.triangle", title: noNetwork ? tr("El recap necesita conexión") : tr("No se ha podido cargar el recap"), text: noNetwork ? tr("Se calcula en el servidor, con lo leído en todos tus dispositivos.") : problem) {
                        Button(tr("Reintentar")) { Task { await load() } }.buttonStyle(.second).padding(.top, 6)
                    }
                } else if recap?.period != period { VStack(spacing: 14) { Ghost(height: 190); Ghost(height: 104) }.accessibilityElement(children: .ignore).accessibilityLabel(tr("Cargando")) }
                if let r = recap, r.period == period {
                    if r.seconds == 0 && r.booksFinished.isEmpty { Blank(icon: "book.closed", title: tr("Aún no has leído en este periodo")) } else { Group { content(r) }.opacity(current ? 1 : 0.45) }
                }
                more
            }
            // As wide as the title above it, up to where a line would be too long.
            .frame(maxWidth: 1100).padding(.horizontal, 20).padding(.bottom, 24).frame(maxWidth: .infinity)
        }
        .background(Color.page)
        .navigationTitle(tr("Recap"))
        .whenBack(!problem.isEmpty) { await load() }
        .toolbar { if let picture, let r = recap, r.period == period { ShareLink(item: picture, preview: SharePreview(tr("Mi recap"), image: picture)) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel(tr("Compartir el recap")) } }
        .refreshable { await load() }
        .onChange(of: model.day) { d in if date == today { date = d }; today = d }
        .task(id: "\(period)\(date)\(model.changes)") { await load() }
    }

    private var more: some View {
        VStack(spacing: 0) {
            way(.profile, "person.text.rectangle", tr("Tu perfil de lector"), tr("Lo que más te gusta, y qué leer ahora"))
            Rectangle().fill(Color.soft).frame(height: 1)
            way(.year, "calendar", tr("Tu año en libros"), tr("Un reto, y lo terminado mes a mes"))
            Rectangle().fill(Color.soft).frame(height: 1)
            way(.achievements, "rosette", tr("Logros"), tr("Lo que has conseguido leyendo"))
        }
        .card()
    }
    private func way(_ room: Room, _ icon: String, _ title: String, _ text: String) -> some View {
        NavigationLink(value: room) { Line(title: title, icon: icon, text: text, leads: true).padding(.vertical, 8) }.buttonStyle(.row)
    }

    @ViewBuilder private func content(_ r: Recap) -> some View {
        Beside {
            time(r)
            // With nothing finished there was a hole here on an iPad: what follows fills it.
            if r.booksFinished.isEmpty { VStack(spacing: 14) { most(r); rank(tr("Autores"), r.topAuthors); rank(tr("Categorías"), r.topCategories) } }
            else { VStack(spacing: 14) { most(r); finished(r) } }
        }
        if !r.booksFinished.isEmpty {
            Beside(even: true) {
                rank(tr("Autores"), r.topAuthors, tall: true)
                rank(tr("Categorías"), r.topCategories, tall: true)
            }
        }
    }
    private func time(_ r: Recap) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Tiempo leído")).font(.footnote).foregroundStyle(Color.quiet)
            Text(Format.duration(r.seconds)).font(.title(.largeTitle)).rolls(on: r.seconds)
            if r.streakDays > 0 { Label(r.streakDays == 1 ? tr("1 día seguido") : tr("\(r.streakDays) días seguidos"), systemImage: "flame").font(.subheadline.weight(.medium)) }
            days(r).padding(.top, 8)
        }.card()
    }
    @ViewBuilder private func most(_ r: Recap) -> some View {
        if let top = r.topBook {
            NavigationLink(value: Book(id: top.id, title: top.title)) {
                HStack(spacing: 14) {
                    Cover(book: Book(id: top.id, title: top.title), width: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("Lo que más has leído")).font(.footnote).foregroundStyle(Color.quiet)
                        Text(top.title).font(.title(.body)).multilineTextAlignment(.leading)
                        Text(Format.duration(top.seconds)).font(.footnote).foregroundStyle(Color.quiet)
                    }
                }.card()
            }.buttonStyle(Pressed())
        }
    }
    @ViewBuilder private func finished(_ r: Recap) -> some View {
        if !r.booksFinished.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(r.booksFinished.count == 1 ? tr("1 libro terminado") : tr("\(r.booksFinished.count) libros terminados")).font(.headline)
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 14) { ForEach(r.booksFinished) { b in NavigationLink(value: b) { Cover(book: b, width: 84) }.buttonStyle(Pressed()) } }.padding(.bottom, 10) }
            }.card()
        }
    }

    @ViewBuilder private func days(_ r: Recap) -> some View {
        let read = Set(r.daysRead)
        if r.period == .year {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                ForEach(0..<12, id: \.self) { i in
                    VStack { Text("\(r.daysRead.filter { $0.dropFirst(5).hasPrefix(String(format: "%02d", i + 1)) }.count)").font(.headline); Text(Format.months[i]).font(.caption2).foregroundStyle(Color.quiet) }
                        .accessibilityElement(children: .combine)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            Text(tr("Días leídos por mes")).font(.caption).foregroundStyle(Color.quiet)
        } else {
            CalendarGrid(calendar: ReadingCalendar(from: r.from, to: r.to, read: read, seconds: here, today: today), today: today)
        }
    }

    @ViewBuilder private func rank(_ title: String, _ rows: [Recap.Amount], tall: Bool = false) -> some View {
        if let most = rows.first?.seconds, most > 0 {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.headline)
                ForEach(rows, id: \.name) { r in
                    VStack(spacing: 6) { HStack(alignment: .firstTextBaseline) { Text(r.name); Spacer(minLength: 12); Text(Format.duration(r.seconds)).foregroundStyle(Color.quiet) }.font(.subheadline); Meter(value: r.seconds / most) }.accessibilityElement(children: .combine)
                }
            }.card(tall: tall)
        }
    }

    private func draw(_ r: Recap) async -> Image? {
        var lines = [tr("\(Format.duration(r.seconds)) de lectura"), r.daysRead.count == 1 ? tr("1 día") : tr("\(r.daysRead.count) días")]
        if !r.booksFinished.isEmpty { lines.append(r.booksFinished.count == 1 ? tr("1 libro terminado") : tr("\(r.booksFinished.count) libros terminados")) }
        if r.booksFinished.isEmpty, let top = r.topBook { lines.append(tr("Sobre todo, «\(top.title)»")) }
        let books = r.booksFinished.isEmpty ? r.topBook.map { [Book(id: $0.id, title: $0.title)] } ?? [] : r.booksFinished
        return await RecapPicture.make(title: Format.period(r.period, from: r.from, to: r.to), lines: lines, books: books)
    }

    private func load() async {
        let asked = (period, date)
        do {
            let r = try await model.api?.recap(asked.0, date: asked.1)
            guard asked == (period, date), !Task.isCancelled else { return }
            if let r, r.period != .year {
                let days = await model.store?.dailySeconds(last: Day.between(r.from, r.to).count, until: r.to) ?? []
                guard asked == (period, date), !Task.isCancelled else { return }
                here = Dictionary(days.map { ($0.day, $0.seconds) }) { $1 }
            }
            recap = r; problem = ""; picture = nil
            if let r, r.seconds > 0 || !r.booksFinished.isEmpty { picture = await draw(r) }
        } catch {
            guard asked == (period, date), !Task.isCancelled else { return }
            // What was there still holds, if it is of this period.
            if !current { recap = nil }
            noNetwork = error is URLError; problem = model.message(error)
        }
    }
}

/// The days in their weeks: the more read, the darker, and with the minutes written for whoever cannot tell the tones apart.
private struct CalendarGrid: View {
    let calendar: ReadingCalendar, today: String
    private var timed: Bool { calendar.days.contains { $0.minutes != nil } }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(LeerCore.Format.weekdays.enumerated().map { (id: "letra-\($0)", name: $1) }, id: \.id) { d in Text(d.name).font(.caption2).foregroundStyle(Color.quiet).accessibilityHidden(true) }
                ForEach((0..<calendar.before).map { "hueco-\($0)" }, id: \.self) { _ in Color.clear.frame(height: 1).accessibilityHidden(true) }
                ForEach(calendar.days) { d in cell(d) }
            }
            // Seven to a row: past a certain size the figures would not fit. VoiceOver reads them all the same.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            if timed { Text(tr("Debajo de cada día, los minutos leídos en este dispositivo.")).font(.caption).foregroundStyle(Color.quiet) }
        }
    }
    private func cell(_ d: ReadingCalendar.Cell) -> some View {
        let shape = RoundedRectangle(cornerRadius: min(10, Appearance.shared.corners.block))
        let full = d.level == 4
        return VStack(spacing: 1) {
            Text(String(d.number)).font(.footnote.weight(.medium))
            if timed {
                // A tick for what was read on another device: how long, only the total knows.
                Group { if let m = d.minutes { Text(String(m)) } else if d.read { Image(systemName: "checkmark") } else { Text(" ") } }.font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .monospacedDigit()
        .foregroundStyle(full ? Color.onLeaf : d.read ? Color.ink : Color.quiet)
        .frame(maxWidth: .infinity, minHeight: timed ? 44 : 36)
        .background { shape.fill(d.level == 0 ? Color.soft.opacity(d.ahead ? 0.45 : 1) : Color.leaf.opacity([0, 0.16, 0.27, 0.38, 1][d.level])) }
        .overlay { if d.day == today { shape.strokeBorder(Color.ink.opacity(0.7), lineWidth: 1.5) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(d))
    }
    private func spoken(_ d: ReadingCalendar.Cell) -> String {
        var parts = [String(d.number)]
        if let m = d.minutes { parts += [tr("leído"), tr("\(m) min")] } else if !d.ahead { parts.append(d.read ? tr("leído") : tr("sin leer")) }
        return parts.joined(separator: ", ")
    }
}
