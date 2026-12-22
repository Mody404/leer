import SwiftUI

@main
struct LeerApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var look = Appearance.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.downloads)
                .environmentObject(look)
                .preferredColorScheme(look.dark.map { $0 ? .dark : .light })
        }
        .onChange(of: phase) { now in
            if now == .active { Task { await model.sync?.now() } }
            if now == .background { model.leaving() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var look: Appearance

    var body: some View {
        Group {
            if model.user == nil { LoginView() } else { Tabs() }
        }
        .id(look.signature)
        .tint(Color.ink)
        .sheet(isPresented: $model.account) { AccountView().tint(Color.ink) }
        .fullScreenCover(item: $model.reading) { book in
            ReaderView(book: book).environmentObject(model).environmentObject(model.downloads)
        }
    }
}

private struct Tabs: View {
    var body: some View {
        TabView {
            Tab { HomeView() }.tabItem { Label("Leyendo", systemImage: "book") }
            Tab { LibraryView(query: .init(), title: "Biblioteca") }.tabItem { Label("Biblioteca", systemImage: "books.vertical") }
            Tab { DownloadsView() }.tabItem { Label("Descargas", systemImage: "arrow.down.circle") }
            Tab { RecapView() }.tabItem { Label("Recap", systemImage: "chart.bar") }
        }
    }

    private struct Tab<Content: View>: View {
        @ViewBuilder var content: () -> Content
        var body: some View { NavigationStack { content().destinations() } }
    }
}
