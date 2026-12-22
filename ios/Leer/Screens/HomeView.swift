import LeerCore
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var home: Home?
    @State private var unsent: [String: Double] = [:]
    @State private var problem = ""
    @State private var ideas: [Suggestion] = []
    @State private var today = 0
    @State private var chosen: Book?
    @AppStorage("meta") private var goal = 20

    private func progress(_ b: Book) -> Double { unsent[b.id] ?? b.progress ?? 0 }
    private var saved: URL { AppModel.folder.appendingPathComponent("inicio-\(model.user?.id ?? 0)-\(model.server?.host ?? "").json") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if !problem.isEmpty { Text(problem).font(.subheadline).foregroundStyle(Color.quiet).card() }
                if let current = home?.continueReading.first { hero(current) }
                if let home, home.continueReading.isEmpty { Blank(icon: "book", title: "Aún no has empezado ningún libro", text: "Elige uno en la Biblioteca.") }
                if let others = home?.continueReading.dropFirst(), !others.isEmpty {
                    row("También en curso") {
                        ForEach(others) { b in
                            NavigationLink(value: b) { VStack(spacing: 8) { Cover(book: b); Meter(value: progress(b)).frame(width: 104) } }.bookMenu(b)
                        }
                    }
                }
                goalCard
                if !ideas.isEmpty {
                    row("Para ti") {
                        ForEach(ideas) { i in
                            NavigationLink(value: i.book) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Cover(book: i.book, width: 120)
                                    Text(i.reason).font(.caption).foregroundStyle(Color.quiet).lineLimit(2).multilineTextAlignment(.leading).frame(width: 120, alignment: .leading)
                                }
                            }.bookMenu(i.book)
                        }
                    }
                }
                Button { Task { chosen = try? await model.api?.surprise() } } label: { Label("Sorpréndeme con un libro", systemImage: "shuffle").frame(maxWidth: .infinity) }.buttonStyle(Filled(secondary: true))
                if let new = home?.recentlyAdded, !new.isEmpty {
                    row("Recién llegados") { ForEach(new) { b in NavigationLink(value: b) { Cover(book: b) }.bookMenu(b) } }
                }
            }
            .buttonStyle(.plain).padding(.vertical, 12).padding(.horizontal, 20)
        }
        .overlay { if home == nil && problem.isEmpty { ProgressView() } }
        .background(Color.page)
        .navigationTitle("Leyendo")
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                NavigationLink { NotebookView() } label: { Image(systemName: "highlighter") }.accessibilityLabel("Tus subrayados")
                Button { model.account = true } label: { Image(systemName: "person.crop.circle") }.accessibilityLabel("Tu cuenta")
            }
        }
        .navigationDestination(isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } })) { if let chosen { BookView(summary: chosen) } }
        .refreshable { await load() }
        .task(id: model.changes) { await load() }
    }

    private func hero(_ b: Book) -> some View {
        HStack(alignment: .top, spacing: 18) {
            NavigationLink(value: b) { Cover(book: b, width: 116) }
            VStack(alignment: .leading, spacing: 6) {
                Text(b.title).font(.title(.title3).weight(.medium)).lineLimit(3)
                Text(b.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Color.quiet).lineLimit(2)
                Spacer(minLength: 6)
                HStack(spacing: 10) { Meter(value: progress(b)); Text(Format.percent(progress(b))).font(.footnote).monospacedDigit().foregroundStyle(Color.quiet) }
                Button { model.reading = b } label: { Label("Continuar", systemImage: "book.fill") }.buttonStyle(Filled()).padding(.top, 6)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .card()
    }

    private var goalCard: some View {
        let done = Double(today) / Double(max(1, goal) * 60)
        return Menu {
            Picker("Meta diaria", selection: $goal) { ForEach([10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { Text("\($0) minutos al día").tag($0) } }
        } label: {
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Color.soft, lineWidth: 6)
                    Circle().trim(from: 0, to: min(1, done)).stroke(Color.leaf, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                    if done >= 1 { Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(Color.leaf) }
                }
                .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text(done >= 1 ? "Meta de hoy cumplida" : "Hoy en este dispositivo").font(.subheadline.weight(.medium)).foregroundStyle(Color.ink)
                    Text("\(today / 60) de \(goal) minutos").font(.footnote).foregroundStyle(Color.quiet)
                }
                Spacer()
            }.card()
        }
        .accessibilityLabel("Meta diaria: \(today / 60) de \(goal) minutos")
    }

    private func row(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            ScrollView(.horizontal, showsIndicators: false) { LazyHStack(alignment: .top, spacing: 16) { content() }.padding(.horizontal, 20).padding(.bottom, 14) }
                .padding(.horizontal, -20)
        }
    }

    private func load() async {
        guard let api = model.api else { return }
        unsent = await model.store?.unsentProgress() ?? [:]
        today = await model.store?.seconds(on: Day.today()) ?? 0
        do {
            let h = try await api.home()
            home = h; problem = ""
            try? JSONEncoder().encode(h).write(to: saved, options: .atomic)
            if let s = try? await api.suggestions(day: Day.today()), !Task.isCancelled { ideas = s }
        } catch is CancellationError {} catch let e as URLError where e.code == .cancelled {} catch {
            if home == nil { home = try? JSONDecoder().decode(Home.self, from: Data(contentsOf: saved)) }
            problem = model.message(error)
        }
    }
}
