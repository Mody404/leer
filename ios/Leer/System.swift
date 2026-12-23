import AppIntents
import CoreSpotlight
import LeerCore
import UniformTypeIdentifiers

/// The downloaded books in the search of the device. Only those: they are the ones that can be opened anywhere.
enum Finder {
    private static let group = "descargas"

    static func offer(_ books: [Book]) {
        guard CSSearchableIndex.isIndexingAvailable(), !books.isEmpty else { return }
        Task.detached(priority: .utility) { put(books) }
    }
    private static let key = "buscador"
    /// All of them, when the app opens. The system keeps them: only if they have changed, or now and then in case it has dropped them.
    static func offerAll(_ books: [Book]) {
        let words = books.map { "\($0.id) \($0.title)" }.sorted().joined(separator: "|"), week = Int(Date().timeIntervalSince1970 / 604_800)
        let mark = "\(week)-" + String(words.utf8.reduce(UInt64(0xcbf2_9ce4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }, radix: 16)
        guard !books.isEmpty, UserDefaults.standard.string(forKey: key) != mark else { return }
        offer(books)
        UserDefaults.standard.set(mark, forKey: key)
    }
    private static func put(_ books: [Book]) {
        let items: [CSSearchableItem] = books.map { b in
            let about = CSSearchableItemAttributeSet(contentType: b.format == .pdf ? UTType.pdf : UTType.epub)
            about.title = b.title
            about.contentDescription = ([b.authors.joined(separator: ", "), b.series ?? ""]).filter { !$0.isEmpty }.joined(separator: "\n")
            about.authorNames = b.authors
            let item = CSSearchableItem(uniqueIdentifier: b.id, domainIdentifier: group, attributeSet: about)
            item.expirationDate = .distantFuture
            return item
        }
        CSSearchableIndex.default().indexSearchableItems(items, completionHandler: nil)
    }
    static func remove(_ ids: Set<String>) { CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: Array(ids), completionHandler: nil) }
    static func clear() { UserDefaults.standard.removeObject(forKey: key); CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [group], completionHandler: nil) }
}

// MARK: Siri and Shortcuts

struct ContinueReading: AppIntent {
    static let title: LocalizedStringResource = "Continuar leyendo"
    static let description = IntentDescription("Abre el último libro por donde lo dejaste.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        Shortcuts.shared.asked = .continueReading
        return .result()
    }
}
struct FindBook: AppIntent {
    static let title: LocalizedStringResource = "Buscar un libro"
    static let description = IntentDescription("Abre la búsqueda de tu biblioteca.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        Shortcuts.shared.asked = .search
        return .result()
    }
}
struct SpokenShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ContinueReading(), phrases: ["Continuar leyendo en \(.applicationName)", "Abre mi libro en \(.applicationName)"], shortTitle: "Continuar leyendo", systemImageName: "book")
        AppShortcut(intent: FindBook(), phrases: ["Buscar un libro en \(.applicationName)"], shortTitle: "Buscar un libro", systemImageName: "magnifyingglass")
    }
}
