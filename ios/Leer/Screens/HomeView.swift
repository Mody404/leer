import LeerCore
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var home: Home?
    @State private var unsent: [String: Double] = [:]
    @State private var problem = ""
    @State private var account = false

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
                            NavigationLink(value: b) { VStack(spacing: 8) { Cover(book: b); Meter(value: progress(b)).frame(width: 104) } }
                        }
                    }
                }
                if let new = home?.recentlyAdded, !new.isEmpty {
                    row("Recién llegados") { ForEach(new) { b in NavigationLink(value: b) { Cover(book: b) } } }
                }
            }
            .buttonStyle(.plain).padding(.vertical, 12).padding(.horizontal, 20)
        }
        .overlay { if home == nil && problem.isEmpty { ProgressView() } }
        .background(Color.page)
        .navigationTitle("Leyendo")
        .toolbar { Button { account = true } label: { Image(systemName: "person.crop.circle") }.accessibilityLabel("Tu cuenta") }
        .sheet(isPresented: $account) { AccountView() }
        .refreshable { await load() }
        .task(id: model.changes) { await load() }
    }

    private func hero(_ b: Book) -> some View {
        HStack(alignment: .top, spacing: 18) {
            NavigationLink(value: b) { Cover(book: b, width: 116) }
            VStack(alignment: .leading, spacing: 6) {
                Text(b.title).font(.system(.title3, design: .serif).weight(.medium)).lineLimit(3)
                Text(b.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Color.quiet).lineLimit(2)
                Spacer(minLength: 6)
                HStack(spacing: 10) { Meter(value: progress(b)); Text(Format.percent(progress(b))).font(.footnote).monospacedDigit().foregroundStyle(Color.quiet) }
                Button { model.reading = b } label: { Label("Continuar", systemImage: "book.fill") }.buttonStyle(Filled()).padding(.top, 6)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .card()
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
        do {
            let h = try await api.home()
            home = h; problem = ""
            try? JSONEncoder().encode(h).write(to: saved, options: .atomic)
        } catch is CancellationError {} catch let e as URLError where e.code == .cancelled {} catch {
            if home == nil { home = try? JSONDecoder().decode(Home.self, from: Data(contentsOf: saved)) }
            problem = model.message(error)
        }
    }
}
