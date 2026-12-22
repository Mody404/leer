import Combine
import LeerCore
@_spi(ExperimentalTargetElement) import ReadiumNavigator
import ReadiumShared
import ReadiumStreamer
import UIKit

enum OpenError: Error { case damaged }

@MainActor
final class EpubModel: ReadingModel {
    @Published var footnote: String?
    @Published var touched: Mark?
    @Published var writingNote: Mark?
    @Published var picture: UIImage?
    /// An image that has just been tapped and can be enlarged.
    @Published var offered: UIImage?
    @Published var voice: Voice?

    fileprivate let publication: Publication
    private let navigator: EPUBNavigatorViewController
    fileprivate let host: EpubHost
    private var taps = Taps()
    private var beforeTurn: Locator?
    private var chapterSizes: [String: Int] = [:]
    private var total = 0
    private var chapterHref = ""

    static func open(_ file: URL, book: Book, app: AppModel, opening: Opening) async throws -> EpubModel {
        let http = DefaultHTTPClient()
        let retriever = AssetRetriever(httpClient: http)
        guard let url = FileURL(url: file), case .success(let asset) = await retriever.retrieve(url: url),
              case .success(let publication) = await PublicationOpener(parser: DefaultPublicationParser(httpClient: http, assetRetriever: retriever, pdfFactory: DefaultPDFDocumentFactory())).open(asset: asset, allowUserInteraction: false),
              !publication.readingOrder.isEmpty
        else { throw OpenError.damaged }
        let start: Locator?
        if let p = opening.position { start = await Self.locator(p.location, text: nil, progress: p.progress, in: publication) } else { start = nil }
        return try EpubModel(publication: publication, start: start, book: book, app: app, opening: opening)
    }

    /// Finds a saved place in the book, whichever app wrote it down.
    private static func locator(_ location: String, text: String?, progress: Double?, in publication: Publication) async -> Locator? {
        switch Place(location) {
        case .locator(let json):
            if let l = try? Locator(jsonString: json), publication.linkWithHREF(l.href) != nil { return l }
        case .chapter(let n) where publication.readingOrder.indices.contains(n) && text != nil:
            if var l = await publication.locate(publication.readingOrder[n]) { l.text = .init(highlight: text); return l }
        case .chapter(let n) where publication.readingOrder.indices.contains(n) && progress == nil:
            return await publication.locate(publication.readingOrder[n])
        default: break
        }
        guard let progress, progress > 0 else { return nil }
        return await publication.locate(progression: min(progress, 0.9999))
    }

    private init(publication: Publication, start: Locator?, book: Book, app: AppModel, opening: Opening) throws {
        self.publication = publication
        let settings = ReaderSettings.load()
        let dark = UITraitCollection.current.userInterfaceStyle == .dark
        navigator = try EPUBNavigatorViewController(publication: publication, initialLocation: start, config: .init(
            preferences: Self.preferences(settings, paper: settings.theme.paper(deviceIsDark: dark)),
            editingActions: [
                EditingAction(title: "Subrayar", action: #selector(EpubHost.highlightSelection)),
                EditingAction(title: "Nota", action: #selector(EpubHost.annotateSelection)),
                EditingAction(title: "Escuchar", action: #selector(EpubHost.listenSelection)),
            ] + EditingAction.defaultActions,
            decorationTemplates: HTMLDecorationTemplate.defaultTemplates().merging([Self.drawn: HTMLDecorationTemplate(layout: .boxes, element: { d in
                "<div style=\"box-sizing:border-box;\((d.style.config as? String) ?? "")\"/>"
            })]) { $1 },
            fontFamilyDeclarations: [FullPages().eraseToAnyHTMLFontFamilyDeclaration()]
        ))
        host = EpubHost(navigator: navigator)
        super.init(book: book, app: app, opening: opening)
        deviceIsDark = dark
        host.model = self
        navigator.delegate = self
        navigator.addObserver(.activate { [weak self] event in await self?.tapped(event); return true })
        navigator.addObserver(.key { [weak self] event in
            guard let self else { return false }
            switch event.key {
            case .arrowRight, .space, .pageDown: await self.navigator.goRight(options: .none); return true
            case .arrowLeft, .pageUp: await self.navigator.goLeft(options: .none); return true
            default: return false
            }
        })
        navigator.observeDecorationInteractions(inGroup: "subrayados") { [weak self] e in self?.touch(e.decoration.id) }
        navigator.observeDecorationInteractions(inGroup: "notas") { [weak self] e in self?.touch(e.decoration.id) }
        Task { await readContents() }
    }

    private static let drawn: Decoration.Style.Id = "leer"

    private func touch(_ id: String) { bars = false; touched = marks.first { $0.id == id } }

    private func readContents() async {
        if let sizes = try? await publication.positionsByReadingOrder().get() {
            for (link, positions) in zip(publication.readingOrder, sizes) { chapterSizes[link.url().removingFragment().string] = positions.count }
            total = sizes.reduce(0) { $0 + $1.count }
            if let l = navigator.currentLocation { describe(l) }
        }
        let links = (try? await publication.tableOfContents().get()) ?? []
        var entries: [TocEntry] = []
        func add(_ list: [Link], _ depth: Int) {
            for link in list {
                let href = link.url().removingFragment().string
                entries.append(TocEntry(id: entries.count, title: link.title ?? "Sin título", depth: depth, go: { [weak self] in self?.jump(to: link) }, isCurrent: { [weak self] in self?.chapterHref == href }))
                add(link.children, depth + 1)
            }
        }
        add(links, 0)
        toc = entries
    }

    private func jump(to link: Link) {
        if let here = navigator.currentLocation { leaving { [weak self] in self?.show(here) } }
        bars = false
        Task { _ = await navigator.go(to: link, options: .none) }
    }
    private func show(_ l: Locator) { Task { _ = await navigator.go(to: l, options: .none) } }

    // MARK: Taps

    private func tapped(_ event: PointerEvent) async {
        offered = nil
        let action = taps.tap(at: ProcessInfo.processInfo.systemUptime, x: event.location.x, y: event.location.y, width: navigator.view.bounds.width, barsShown: bars, turnsPages: !settings.scroll, oneHand: settings.oneHand)
        switch action {
        case .showBars:
            bars = true
            if let image = event.targetElement?.content as? ImageContentElement, let data = try? await publication.get(image.embeddedLink)?.read().get() { offered = UIImage(data: data) }
        case .hideBars: bars = false
        case .turnLeft, .turnRight:
            beforeTurn = navigator.currentLocation
            let options = NavigatorGoOptions(animated: settings.animated && !UIAccessibility.isReduceMotionEnabled)
            if action == .turnLeft { await navigator.goLeft(options: options) } else { await navigator.goRight(options: options) }
            if voice?.playing == true { voice?.start() }
        case .undoAndShowBars:
            bars = true
            guard let l = beforeTurn else { return }
            // The page may still be sliding, and until it settles the navigator turns requests away.
            for _ in 0..<20 { if await navigator.go(to: l, options: .none) { break }; try? await Task.sleep(for: .milliseconds(50)) }
        }
    }

    // MARK: ReadingModel

    override var view: UIViewController { host }
    override var pageIsWhole: Bool { !settings.scroll }
    /// The same with the status bar on or off: if they changed, so would every page. The line at the foot needs its own room.
    override func margins(safe: (top: CGFloat, bottom: CGFloat)) -> (top: CGFloat, bottom: CGFloat) {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        return (max(safe.top, pad ? 48 : 28), max(safe.bottom, pad ? 20 : 0) + 34)
    }
    override var canListen: Bool { PublicationSpeechSynthesizer.canSpeak(publication: publication) }

    /// Short enough for the server, and without the text around it: that is only of use for a highlight.
    private static func write(_ l: Locator, keepText: Bool = false) -> String? {
        var l = l
        l.text = keepText ? .init(after: l.text.after.map { String($0.prefix(40)) }, before: l.text.before.map { String($0.suffix(40)) }, highlight: l.text.highlight.map { String($0.prefix(4000)) }) : .init()
        return try? l.jsonString()
    }
    override var currentPlace: (location: String, label: String)? {
        guard let l = navigator.currentLocation, let json = Self.write(l) else { return nil }
        return (json, l.title ?? chapter)
    }
    override func go(to location: String, text: String?) {
        Task { if let l = await Self.locator(location, text: text, progress: nil, in: publication) { _ = await navigator.go(to: l, options: .none) } else { say("No se encuentra ese sitio en el libro") } }
    }
    override func go(toProgress p: Double) {
        if let here = navigator.currentLocation { leaving { [weak self] in self?.show(here) } }
        Task { if let l = await publication.locate(progression: min(p, 0.9999)) { _ = await navigator.go(to: l, options: .none) } }
    }

    static func preferences(_ s: ReaderSettings, paper: ReaderTheme.Paper) -> EPUBPreferences {
        EPUBPreferences(
            backgroundColor: ReadiumNavigator.Color(rawValue: paper.background),
            fontFamily: s.font.isEmpty ? nil : FontFamily(rawValue: s.font),
            fontSize: s.size,
            fontWeight: s.bold ? 1.6 : nil,
            hyphens: s.hyphens ? nil : false,
            lineHeight: s.spacing,
            pageMargins: s.margins,
            // The engine only takes spacing and alignment from us when it may set the book's own style aside.
            publisherStyles: s.spacing == nil && s.align == .book && s.hyphens,
            scroll: s.scroll,
            textAlign: s.align == .justified ? .justify : s.align == .left ? .left : nil,
            textColor: ReadiumNavigator.Color(rawValue: paper.text),
            theme: paper.isDark ? .dark : .light
        )
    }
    override func applySettings() {
        navigator.submitPreferences(Self.preferences(settings, paper: paper))
        host.view.backgroundColor = UIColor(rgb: paper.background)
        voice?.rate = settings.voiceRate
        if let l = navigator.currentLocation { describe(l) }
    }

    override func drawMarks() {
        let list = highlights
        Task {
            var tints: [Decoration] = [], lines: [Decoration] = []
            for m in list {
                guard let l = await Self.locator(m.location, text: m.text, progress: nil, in: publication) else { continue }
                let tint = UIColor(rgb: (m.color ?? .amarillo).rgb)
                tints.append(Decoration(id: m.id, locator: l, style: .init(id: Self.drawn, config: m.style.css((m.color ?? .amarillo).rgb))))
                if !(m.note ?? "").isEmpty { lines.append(Decoration(id: m.id, locator: l, style: .underline(tint: tint))) }
            }
            navigator.apply(decorations: tints, in: "subrayados")
            navigator.apply(decorations: lines, in: "notas")
        }
    }

    override func results(for query: String) -> AsyncStream<Hit> {
        AsyncStream { out in
            let task = Task {
                defer { out.finish() }
                guard case .success(let iterator) = await publication.search(query: query) else { return }
                var n = 0
                while !Task.isCancelled, let page = try? await iterator.next().get() {
                    for l in page.locators {
                        out.yield(Hit(id: n, before: String((l.text.before ?? "").suffix(50)), match: l.text.highlight ?? query, after: String((l.text.after ?? "").prefix(70)), place: l.title ?? "",
                                      go: { [weak self] in if let here = self?.navigator.currentLocation { self?.leaving { self?.show(here) } }; self?.bars = false; self?.show(l) }))
                        n += 1
                    }
                }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    override func close() { voice?.stop(); super.close() }

    // MARK: Selected text

    @discardableResult
    func highlightSelection(_ color: HighlightColor = .init(rawValue: UserDefaults.standard.string(forKey: "color") ?? "") ?? .amarillo) -> Mark? {
        guard let s = navigator.currentSelection, let json = Self.write(s.locator, keepText: true) else { return nil }
        navigator.clearSelection()
        if let same = highlights.first(where: { var plain = $0; plain.style = .relleno; var new = Mark(bookId: "", location: json, label: ""); new.style = .relleno; return plain.location == new.location }) { return same }
        var m = Mark(bookId: book.id, location: json, label: s.locator.title ?? chapter, color: color, text: s.locator.text.highlight ?? "", note: "")
        m.style = HighlightStyle(rawValue: UserDefaults.standard.string(forKey: "estilo") ?? "") ?? .relleno
        put(m)
        return m
    }
    func annotateSelection() { writingNote = highlightSelection() }
    func listenSelection() {
        guard let l = navigator.currentSelection?.locator else { return }
        navigator.clearSelection()
        listen(from: l)
    }

    func listen(from l: Locator? = nil) {
        bars = false
        if voice == nil { voice = Voice(publication: publication, navigator: navigator, book: book, rate: settings.voiceRate) { [weak self] problem in self?.voice = nil; if let problem { self?.say(problem) } } }
        voice?.start(from: l)
    }

    // MARK: Where the reader is

    private func describe(_ l: Locator) {
        chapter = l.title ?? ""
        let href = l.href.removingFragment().string
        chapterHref = href
        // One position is about 1024 characters, most of a minute's reading.
        let left = Double(chapterSizes[href] ?? 0) * (1 - (l.locations.progression ?? 0)) * 0.85
        let minutes = Int(left.rounded(.up))
        guard settings.foot != .none else { foot = ""; return }
        if settings.foot == .percent { foot = LeerCore.Format.percent(l.locations.totalProgression ?? progress); return }
        var parts: [String] = []
        if settings.foot == .pages, let p = l.locations.position, total > 0 { parts.append("\(p) de \(total)") }
        if settings.foot == .time, minutes > 0, chapterSizes[href] != nil { parts.append(minutes == 1 ? "1 min para acabar el capítulo" : "\(minutes) min para acabar el capítulo") }
        foot = parts.joined(separator: "   ")
    }
}

extension EpubModel: EPUBNavigatorDelegate {
    func navigatorContentInset(_ navigator: VisualNavigator) -> UIEdgeInsets? {
        // Books with a fixed page draw it whole inside the screen by themselves.
        guard publication.metadata.layout != .fixed else { return nil }
        let safe = host.view.window?.safeAreaInsets ?? .zero, m = margins(safe: (safe.top, safe.bottom))
        return UIEdgeInsets(top: m.top, left: 0, bottom: m.bottom, right: 0)
    }
    func navigator(_ navigator: Navigator, locationDidChange l: Locator) {
        describe(l)
        if let json = Self.write(l) { moved(to: json, progress: l.locations.totalProgression ?? progress) }
    }
    func navigator(_ navigator: Navigator, presentError error: NavigatorError) {}
    func navigator(_ navigator: Navigator, didFailToLoadResourceAt href: RelativeURL, withError error: ReadError) { say("No se puede abrir una parte de este libro") }
    func navigator(_ navigator: Navigator, shouldNavigateToNoteAt link: Link, content: String, referrer: String?) -> Bool {
        let text = Note.text(content)
        if text.isEmpty { return true }
        footnote = text
        return false
    }
    func navigator(_ navigator: VisualNavigator, shouldNavigateToLink link: Link) -> Bool {
        if let here = self.navigator.currentLocation { leaving { [weak self] in self?.show(here) } }
        return true
    }
}

/// Holds the page, and takes what is chosen from the menu over selected text.
final class EpubHost: UIViewController {
    weak var model: EpubModel?
    private let navigator: EPUBNavigatorViewController
    init(navigator: EPUBNavigatorViewController) { self.navigator = navigator; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(navigator)
        navigator.view.frame = view.bounds
        navigator.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(navigator.view)
        navigator.didMove(toParent: self)
        model?.applySettings()
        model?.drawMarks()
    }
    @objc func highlightSelection() { model?.highlightSelection() }
    @objc func annotateSelection() { model?.annotateSelection() }
    @objc func listenSelection() { model?.listenSelection() }
}

/// Not really a font: it is the way to put a style into each chapter before it is first laid out.
/// Fills every page to its last line. Otherwise a paragraph that would leave a single line behind moves two to the next page,
/// and about a third of the pages end early.
private struct FullPages: HTMLFontFamilyDeclaration {
    let fontFamily: FontFamily = "leer-paginas-llenas"
    let alternates: [FontFamily] = []
    func inject(in html: String, servingFile: (FileURL) throws -> any AbsoluteURL) throws -> String {
        guard let end = html.range(of: "</head>", options: .caseInsensitive) else { return html }
        return html.replacingCharacters(in: end, with: "<style type=\"text/css\">html,body,p,div,li,blockquote{orphans:1 !important;widows:1 !important}</style></head>")
    }
}
