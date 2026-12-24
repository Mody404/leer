import CoreSpotlight
import LeerCore
import SwiftUI
import UIKit
import UserNotifications

@main
struct LeerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @StateObject private var look = Appearance.shared
    @StateObject private var tongue = Tongue.shared
    @Environment(\.scenePhase) private var phase
    @State private var opening = Intro.wanted

    // Before anything else is made: from then on every text asks for its language.
    init() { Tongue.shared.start() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .overlay { if opening { Intro(calm: look.stillness) { opening = false } } }
                .toggleStyle(.soft)
                .environmentObject(model)
                .environmentObject(model.downloads)
                .environmentObject(look)
                .environment(\.locale, Locale(identifier: tongue.code))
                .preferredColorScheme(look.scheme)
        }
        .onChange(of: phase) { now in
            if now == .active { Task { await model.arrived() } }
            if now == .background { model.leaving(); Notifier.plan() }
        }
        .backgroundTask(.appRefresh(Notifier.task)) {
            Notifier.plan()
            await model.lookForNews(aloud: true)
        }
        .commands {
            CommandMenu(tr("Ir a")) { GoTo(model: model) }
            // The search of the system takes the same keys as the one of the library and of the book.
            CommandGroup(replacing: .textEditing) {}
        }
    }
}

/// For a keyboard joined to the iPad. Holding the command key lists them.
private struct GoTo: View {
    @ObservedObject var model: AppModel
    var body: some View {
        // The open book has shortcuts of its own (Keys).
        if model.user != nil, model.reading == nil {
            Button(tr("Leyendo")) { model.tab = .reading }.keyboardShortcut("1", modifiers: .command)
            Button(tr("Descubrir")) { model.tab = .discover }.keyboardShortcut("2", modifiers: .command)
            Button(tr("Biblioteca")) { model.tab = .library }.keyboardShortcut("3", modifiers: .command)
            Button(tr("Descargas")) { model.tab = .downloads }.keyboardShortcut("4", modifiers: .command)
            Button(tr("Recap")) { model.tab = .recap }.keyboardShortcut("5", modifiers: .command)
            Button(tr("Buscar un libro")) { model.search() }.keyboardShortcut("f", modifiers: .command)
            Button(tr("Continuar el último libro")) { if let b = model.lastBook { model.read(b) } }.keyboardShortcut("l", modifiers: .command)
            Button(tr("Tu cuenta")) { model.account = true }.keyboardShortcut(",", modifiers: .command)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var look: Appearance
    @ObservedObject private var tongue = Tongue.shared
    @ObservedObject private var shortcuts = Shortcuts.shared
    @State private var listName = ""
    @State private var listBooks: [Book] = []
    private var naming: Binding<Bool> { Binding<Bool>(get: { model.newListWith != nil }, set: { if !$0 { model.newListWith = nil } }) }

    /// In a piece of its own: all together is too much for the compiler.
    private var dressed: some View {
        Group {
            if model.user == nil { LoginView() } else { Tabs() }
        }
        .id(look.signature + tongue.code)
        .tint(Color.ink)
        // In Descubrir it goes above the two buttons, which are what one keeps touching.
        .overlay(alignment: .bottom) { Notice(saying: model.saying, foot: model.tab == .discover ? 142 : 78) }
    }
    /// What opens over everything does not take the looks of what is under it by itself.
    /// It says for itself what the app has to say: what is written under it cannot be seen.
    private func over<V: View>(_ v: V) -> some View {
        v.overlay(alignment: .bottom) { Notice(saying: model.saying, foot: 28) }
            .environmentObject(model).environmentObject(model.downloads).environmentObject(look).tint(Color.ink).toggleStyle(.soft).onPaper()
    }
    var body: some View {
        let _ = look.dressTitles()
        dressed.onPaper()
        .background { PaperPane(on: look.stillness, white: look.white).allowsHitTesting(false).accessibilityHidden(true) }
        .sheet(isPresented: $model.account) { over(AccountView()).roomy() }
        .background { Color.clear.sheet(item: $model.recommending) { b in over(RecommendSheet(book: b)) } }
        .background { Color.clear.sheet(item: $model.reporting) { b in over(ReportSheet(book: b)) } }
        .onOpenURL { u in
            guard let p = Pairing(u.absoluteString) else { return }
            if model.user == nil { model.pairing = p } else { model.say(tr("Ya has entrado con una cuenta. Cierra la sesión para usar ese código.")) }
        }
        .onReceive(Notifier.shared.$opened) { id in follow(book: id) }
        .onChange(of: model.user?.id) { _ in follow(book: Notifier.shared.opened) }
        .sheet(item: $model.asking) { b in over(OpinionSheet(book: b)) }
        .alert(tr("Lista nueva"), isPresented: naming) {
            TextField(tr("Nombre"), text: $listName)
            Button(tr("Crear")) { model.createList(listName, with: listBooks) }
            Button(tr("Cancelar"), role: .cancel) {}
        } message: { Text(tr("La tendrás en todos tus dispositivos.")) }
        .onChange(of: model.newListWith) { b in if let b { listBooks = b; listName = "" } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in model.newDay() }
        .onContinueUserActivity(CSSearchableItemActionType) { a in found(a) }
        // Hung apart: two on the same view would leave only one working.
        .background { Color.clear.fullScreenCover(isPresented: $model.askingTastes) { TastesView { model.tastesAnswered($0) }.environmentObject(model).tint(Color.ink) } }
        .fullScreenCover(item: $model.reading) { book in
            ReaderView(book: book).environmentObject(model).environmentObject(model.downloads).toggleStyle(.soft).onPaper()
        }
        .onAppear { follow(shortcuts.asked) }
        .onChange(of: shortcuts.asked) { asked in follow(asked) }
    }

    /// A downloaded book chosen in the search of the device.
    private func found(_ a: NSUserActivity) {
        guard let id = a.userInfo?[CSSearchableItemActivityIdentifier] as? String, model.user != nil, model.reading == nil else { return }
        if let b = model.downloads.book(id) { model.go(b, in: .downloads) }
    }

    /// The book of a notice that was touched.
    private func follow(book id: String?) {
        guard let id, model.user != nil else { return }
        Notifier.shared.opened = nil
        guard model.reading == nil else { return }
        Task { if let b = await model.book(id) { model.go(b, in: .library) } }
    }

    /// What was chosen by holding the app's icon.
    private func follow(_ asked: Shortcuts.Kind?) {
        guard let asked else { return }
        shortcuts.asked = nil
        guard model.user != nil else { return }
        model.account = false
        switch asked {
        case .search: if model.reading == nil { model.search() }
        case .continueReading: if model.reading == nil, let b = model.lastBook { model.read(b) }
        }
    }
}

/// A few words at the foot of the screen, for a moment. It listens by itself, so that saying something does not draw anything else again.
private struct Notice: View {
    @ObservedObject var saying: Saying
    let foot: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        ZStack {
            if let text = saying.text {
                Text(text)
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.onInk).multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(Color.ink, in: RoundedRectangle(cornerRadius: Appearance.shared.corners == .square ? 0 : 22))
                    .frame(maxWidth: 480)
                    .padding(.horizontal, 24).padding(.bottom, foot)
                    .transition(still ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(still ? .easeOut(duration: 0.2) : Motion.place, value: saying.text)
        .allowsHitTesting(false)
    }
}

extension AppModel {
    /// The search box is at the start of the library: whatever is on top of it goes.
    func search() { account = false; routes[.library]?.path = NavigationPath(); tab = .library; wantsSearch = true }
}

private struct Tabs: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var wide
    var body: some View {
        TabView(selection: $model.tab) {
            Tab(route: route(.reading), wide: wide) { HomeView() }.tabItem { Label(tr("Leyendo"), systemImage: "book") }.tag(AppTab.reading)
            Tab(route: route(.discover), wide: wide) { DiscoverView() }.tabItem { Label(tr("Descubrir"), systemImage: "rectangle.stack") }.tag(AppTab.discover)
            Tab(route: route(.library), wide: wide) { LibraryView(query: LibraryView.kept, title: tr("Biblioteca"), isRoot: true) }.tabItem { Label(tr("Biblioteca"), systemImage: "books.vertical") }.tag(AppTab.library)
            Tab(route: route(.downloads), wide: wide) { DownloadsView() }.tabItem { Label(tr("Descargas"), systemImage: "arrow.down.circle") }.tag(AppTab.downloads)
            Tab(route: route(.recap), wide: wide) { RecapView() }.tabItem { Label(tr("Recap"), systemImage: "chart.bar") }.tag(AppTab.recap)
        }
        // At the top of an iPad held upright only four fit, and the last one is out of sight. At the foot there is room for all.
        .environment(\.horizontalSizeClass, .compact)
    }

    private func route(_ t: AppTab) -> Route { model.routes[t] ?? Route() }

    private struct Tab<Content: View>: View {
        @ObservedObject var route: Route
        /// The real one, for what is inside.
        let wide: UserInterfaceSizeClass?
        @ViewBuilder var content: () -> Content
        var body: some View { NavigationStack(path: $route.path) { content().destinations() }.environment(\.horizontalSizeClass, wide) }
    }
}

// MARK: The app's icon

/// What appears when the app's icon is held.
@MainActor
final class Shortcuts: ObservableObject {
    enum Kind: String { case continueReading = "leer.continuar", search = "leer.buscar" }
    static let shared = Shortcuts()
    @Published var asked: Kind?
    private init() {}

    func take(_ item: UIApplicationShortcutItem) { asked = Kind(rawValue: item.type) }

    static func offer(_ book: Book?) {
        var items: [UIApplicationShortcutItem] = []
        if let book {
            items.append(UIApplicationShortcutItem(type: Kind.continueReading.rawValue, localizedTitle: tr("Continuar leyendo"), localizedSubtitle: book.title,
                                                   icon: UIApplicationShortcutIcon(systemImageName: "book"), userInfo: nil))
        }
        items.append(UIApplicationShortcutItem(type: Kind.search.rawValue, localizedTitle: tr("Buscar un libro"), localizedSubtitle: nil,
                                               icon: UIApplicationShortcutIcon(systemImageName: "magnifyingglass"), userInfo: nil))
        UIApplication.shared.shortcutItems = items
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = Notifier.shared
        return true
    }
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { Shortcuts.shared.take(item) }
        let c = UISceneConfiguration(name: nil, sessionRole: session.role)
        c.delegateClass = SceneDelegate.self
        return c
    }
}
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        Shortcuts.shared.take(shortcutItem)
        completionHandler(true)
    }
}
