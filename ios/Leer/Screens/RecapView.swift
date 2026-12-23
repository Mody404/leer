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

    private var atPresent: Bool { Day.shift(period, date, 1) > Day.today() }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Picker(tr("Periodo"), selection: $period) { Text(tr("Semana")).tag(Period.week); Text(tr("Mes")).tag(Period.month); Text(tr("Año")).tag(Period.year) }.pickerStyle(.segmented)
                HStack {
                    Button { date = Day.shift(period, date, -1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel(tr("Periodo anterior"))
                    Spacer()
                    if let r = recap, r.period == period { Text(Format.period(r.period, from: r.from, to: r.to)).font(.headline) }
                    Spacer()
                    Button { date = min(Day.today(), Day.shift(period, date, 1)) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.disabled(atPresent).accessibilityLabel(tr("Periodo siguiente"))
                }
                if !problem.isEmpty {
                    Blank(icon: noNetwork ? "wifi.slash" : "exclamationmark.triangle", title: noNetwork ? tr("El recap necesita conexión") : tr("No se ha podido cargar el recap"), text: noNetwork ? tr("Se calcula en el servidor, con lo leído en todos tus dispositivos.") : problem) {
                        Button(tr("Reintentar")) { Task { await load() } }.buttonStyle(Filled(secondary: true)).padding(.top, 6)
                    }
                } else if recap?.period != period { VStack(spacing: 14) { Ghost(height: 190); Ghost(height: 104) }.accessibilityElement(children: .ignore).accessibilityLabel(tr("Cargando")) }
                if let r = recap, r.period == period {
                    if r.seconds == 0 && r.booksFinished.isEmpty { Blank(icon: "book.closed", title: tr("Aún no has leído en este periodo")) } else { content(r) }
                }
                more
            }
            .frame(maxWidth: 620).padding(.horizontal, 20).padding(.bottom, 24).frame(maxWidth: .infinity)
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
            Rectangle().fill(Color.soft).frame(height: 1).padding(.vertical, 4)
            way(.year, "calendar", tr("Tu año en libros"), tr("Un reto, y lo terminado mes a mes"))
            Rectangle().fill(Color.soft).frame(height: 1).padding(.vertical, 4)
            way(.achievements, "rosette", tr("Logros"), tr("Lo que has conseguido leyendo"))
        }
        .card()
    }
    private func way(_ room: Room, _ icon: String, _ title: String, _ text: String) -> some View {
        NavigationLink(value: room) {
            HStack(spacing: 14) {
                Image(systemName: icon).foregroundStyle(Color.leaf).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) { Text(title).font(.callout.weight(.medium)).foregroundStyle(Color.ink); Text(text).font(.footnote).foregroundStyle(Color.quiet).multilineTextAlignment(.leading) }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet).accessibilityHidden(true)
            }
            .frame(minHeight: 52).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func content(_ r: Recap) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Tiempo leído")).font(.footnote).foregroundStyle(Color.quiet)
            Text(Format.duration(r.seconds)).font(.title(size: 40))
            if r.streakDays > 0 { Label(r.streakDays == 1 ? tr("1 día seguido") : tr("\(r.streakDays) días seguidos"), systemImage: "flame").font(.subheadline.weight(.medium)) }
            days(r).padding(.top, 8)
        }.card()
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
            }.buttonStyle(.plain)
        }
        if !r.booksFinished.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(r.booksFinished.count == 1 ? tr("1 libro terminado") : tr("\(r.booksFinished.count) libros terminados")).font(.headline)
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 14) { ForEach(r.booksFinished) { b in NavigationLink(value: b) { Cover(book: b, width: 84) }.buttonStyle(.plain) } }.padding(.bottom, 10) }
            }.card()
        }
        rank(tr("Autores"), r.topAuthors)
        rank(tr("Categorías"), r.topCategories)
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
            Text(tr("Días leídos por mes")).font(.caption).foregroundStyle(Color.quiet)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(Day.between(r.from, r.to), id: \.self) { d in
                    Text(String(Int(d.suffix(2)) ?? 0)).font(.footnote.weight(.medium)).frame(maxWidth: .infinity, minHeight: 36)
                        .background(read.contains(d) ? Color.leaf : Color.soft, in: RoundedRectangle(cornerRadius: min(10, Appearance.shared.corners.block))).foregroundStyle(read.contains(d) ? Color.onLeaf : Color.quiet)
                        .accessibilityLabel("\(d.suffix(2)), \(read.contains(d) ? tr("leído") : tr("sin leer"))")
                }
            }
        }
    }

    @ViewBuilder private func rank(_ title: String, _ rows: [Recap.Amount]) -> some View {
        if let most = rows.first?.seconds, most > 0 {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.headline)
                ForEach(rows, id: \.name) { r in
                    VStack(spacing: 6) { HStack { Text(r.name); Spacer(); Text(Format.duration(r.seconds)).foregroundStyle(Color.quiet) }.font(.subheadline); Meter(value: r.seconds / most) }
                }
            }.card()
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
            recap = r; problem = ""; picture = nil
            if let r, r.seconds > 0 || !r.booksFinished.isEmpty { picture = await draw(r) }
        } catch {
            guard asked == (period, date), !Task.isCancelled else { return }
            recap = nil; noNetwork = error is URLError; problem = model.message(error)
        }
    }
}
