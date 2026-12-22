import LeerCore
import SwiftUI

struct RecapView: View {
    @EnvironmentObject private var model: AppModel
    @State private var period = Period.week
    @State private var date = Day.today()
    @State private var recap: Recap?
    @State private var problem = ""

    private var atPresent: Bool { Day.shift(period, date, 1) > Day.today() }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Picker("Periodo", selection: $period) { Text("Semana").tag(Period.week); Text("Mes").tag(Period.month); Text("Año").tag(Period.year) }.pickerStyle(.segmented)
                HStack {
                    Button { date = Day.shift(period, date, -1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel("Periodo anterior")
                    Spacer()
                    if let r = recap, r.period == period { Text(Format.period(r.period, from: r.from, to: r.to)).font(.headline) }
                    Spacer()
                    Button { date = min(Day.today(), Day.shift(period, date, 1)) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.disabled(atPresent).accessibilityLabel("Periodo siguiente")
                }
                if !problem.isEmpty { Blank(icon: "wifi.slash", title: "El recap necesita conexión") }
                if let r = recap, r.period == period {
                    if r.seconds == 0 && r.booksFinished.isEmpty { Blank(icon: "book.closed", title: "Aún no has leído en este periodo") } else { content(r) }
                }
            }
            .frame(maxWidth: 620).padding(.horizontal, 20).padding(.bottom, 24).frame(maxWidth: .infinity)
        }
        .background(Color.page)
        .navigationTitle("Recap")
        .refreshable { await load() }
        .task(id: "\(period)\(date)\(model.changes)") { await load() }
    }

    @ViewBuilder private func content(_ r: Recap) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tiempo leído").font(.footnote).foregroundStyle(Color.quiet)
            Text(Format.duration(r.seconds)).font(.system(size: 40, weight: .medium, design: .serif))
            if r.streakDays > 0 { Label(r.streakDays == 1 ? "1 día seguido" : "\(r.streakDays) días seguidos", systemImage: "flame").font(.subheadline.weight(.medium)) }
            days(r).padding(.top, 8)
        }.card()
        if let top = r.topBook {
            NavigationLink(value: Book(id: top.id, title: top.title)) {
                HStack(spacing: 14) {
                    Cover(book: Book(id: top.id, title: top.title), width: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Lo que más has leído").font(.footnote).foregroundStyle(Color.quiet)
                        Text(top.title).font(.system(.body, design: .serif).weight(.medium)).multilineTextAlignment(.leading)
                        Text(Format.duration(top.seconds)).font(.footnote).foregroundStyle(Color.quiet)
                    }
                }.card()
            }.buttonStyle(.plain)
        }
        if !r.booksFinished.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(r.booksFinished.count == 1 ? "1 libro terminado" : "\(r.booksFinished.count) libros terminados").font(.headline)
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 14) { ForEach(r.booksFinished) { b in NavigationLink(value: b) { Cover(book: b, width: 84) }.buttonStyle(.plain) } }.padding(.bottom, 10) }
            }.card()
        }
        rank("Autores", r.topAuthors)
        rank("Categorías", r.topCategories)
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
            Text("Días leídos por mes").font(.caption).foregroundStyle(Color.quiet)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(Day.between(r.from, r.to), id: \.self) { d in
                    Text(String(Int(d.suffix(2)) ?? 0)).font(.footnote.weight(.medium)).frame(maxWidth: .infinity, minHeight: 36)
                        .background(read.contains(d) ? Color.leaf : .soft, in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(read.contains(d) ? Color.onInk : .quiet)
                        .accessibilityLabel("\(d.suffix(2)), \(read.contains(d) ? "leído" : "sin leer")")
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

    private func load() async {
        do { recap = try await model.api?.recap(period, date: date); problem = "" } catch { if !Task.isCancelled { recap = nil; problem = model.message(error) } }
    }
}
