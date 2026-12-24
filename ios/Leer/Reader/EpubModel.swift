import Combine
import LeerCore
@_spi(ExperimentalTargetElement) import ReadiumNavigator
import ReadiumShared
import ReadiumStreamer
import UIKit

enum OpenError: Error { case damaged, protected, locked, wrongPassword }

@MainActor
final class EpubModel: ReadingModel {
    @Published var picture: UIImage?
    /// An image that has just been tapped and can be enlarged.
    @Published var offered: UIImage?
    @Published var voice: Voice?
    let scroller = SelfScroller()

    fileprivate let publication: Publication
    private let navigator: EPUBNavigatorViewController
    fileprivate let host: EpubHost
    private var turner: PageTurner?

    private var taps = TapRun()
    private var clock = TapClock()
    /// The last tap that turned the page.
    private var turned: (at: TimeInterval, place: CGPoint)?
    /// Pages still to turn: to the right if positive. Taps that come while one is being turned wait here.
    private var pending = 0
    private var turning = false
    /// Counts the jumps, to other places and by turning the device: a page still being turned when one comes must not move it afterwards.
    private var jumps = 0
    /// Where a jump is going, until the page says it is there.
    private var heading: Locator?
    /// The jump has been made, and only the page has to say so.
    private var made = false
    /// Where each bookmark is, once read.
    private var bookmarkPlaces: [String: (href: String, at: Double)?] = [:]
    private var read: [String: Locator] = [:]
    /// When there was no page left to turn to.
    private var stuck: TimeInterval = 0
    /// Where the voice went on to with the screen locked.
    private var heardAt: Locator?
    /// Which of the last trips is the one that counts.
    private var trip = 0
    private var applied: EPUBPreferences?
    private var drawing: Task<Void, Never>?

    /// The files of the book, in order, and what part of it each one is.
    private struct Part { let href: String; let start: Double; let end: Double; let positions: Int }
    private var parts: [Part] = []
    private var total = 0
    private var chapterLinks: [(start: Double, link: Link)] = []

    private var pace = PaceMeter()
    private var secondsPerPosition: Double?

    /// Where the reader was before turning the device, and until when what the page says is only it settling down.
    private var steady: Locator?
    private var settlingUntil: Date?
    /// Where the book opened.
    private var firstSeen: Locator?
    /// Until then what moves is the page settling, not the reader.
    private var quietUntil = Date.distantFuture
    /// When the last jump got where it was going.
    private var landed: Date?
    private var gestures: PageGestures?
    private var pencil: PencilWatch?
    private var moving: AnyCancellable?

    static func open(_ file: URL, book: Book, app: AppModel, opening: Opening, at place: String?) async throws -> EpubModel {
        let http = DefaultHTTPClient()
        let retriever = AssetRetriever(httpClient: http)
        guard let url = FileURL(url: file), case .success(let asset) = await retriever.retrieve(url: url),
              case .success(let publication) = await PublicationOpener(parser: DefaultPublicationParser(httpClient: http, assetRetriever: retriever, pdfFactory: DefaultPDFDocumentFactory())).open(asset: asset, allowUserInteraction: false),
              !publication.readingOrder.isEmpty
        else { throw OpenError.damaged }
        if publication.isRestricted { throw OpenError.protected }
        var start: Locator?
        if let place { start = await Self.locator(place, text: nil, progress: nil, in: publication) }
        // One marked as finished by hand has no place: it opens at the beginning.
        if start == nil, let p = opening.position, !(p.finished && p.location.isEmpty) { start = await Self.locator(p.location, text: nil, progress: p.progress, in: publication) }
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
        let settings = ReaderSettings.load(for: book.id)
        let dark = UITraitCollection.current.userInterfaceStyle == .dark
        let first = Self.preferences(settings, paper: settings.paper(deviceIsDark: dark, night: settings.isNight), wide: false)
        navigator = try EPUBNavigatorViewController(publication: publication, initialLocation: start, config: .init(
            preferences: first,
            // The system adds its own dictionary to these.
            editingActions: [
                EditingAction(title: tr("Subrayar"), action: #selector(EpubHost.highlightSelection)),
                EditingAction(title: tr("Nota"), action: #selector(EpubHost.annotateSelection)),
                EditingAction(title: tr("Escuchar"), action: #selector(EpubHost.listenSelection)),
                EditingAction(title: tr("¿Quién es?"), action: #selector(EpubHost.askSelection)),
                EditingAction(title: tr("Guardar palabra"), action: #selector(EpubHost.keepSelection)),
            ] + EditingAction.defaultActions,
            decorationTemplates: HTMLDecorationTemplate.defaultTemplates().merging([Self.drawn: HTMLDecorationTemplate(layout: .boxes, element: { d in
                "<div style=\"box-sizing:border-box;\((d.style.config as? String) ?? "")\"/>"
            })]) { $1 },
            fontFamilyDeclarations: [FullPages().eraseToAnyHTMLFontFamilyDeclaration()]
        ))
        host = EpubHost(navigator: navigator)
        super.init(book: book, app: app, opening: opening)
        applied = first
        host.model = self
        navigator.delegate = self
        navigator.addObserver(TapObserver(onTap: { [weak self] event in self?.tapped(event) }, onDrag: { [weak self] in self?.travel = .turned }))
        navigator.addObserver(.key { [weak self] event in self?.pressed(event.key) ?? false })
        navigator.observeDecorationInteractions(inGroup: "subrayados") { [weak self] e in self?.touch(e.decoration.id) }
        navigator.observeDecorationInteractions(inGroup: "notas") { [weak self] e in self?.touch(e.decoration.id) }
        host.onLift = { [weak self] t, p in self?.lifted(t, p) }
        host.onEdgeSwipe = { [weak self] left in self?.swiped(left: left) }
        scroller.onBottom = { [weak self] in await self?.scrollOn() ?? false }
        scroller.held = { [weak self] in self?.panel != nil || self?.asksPlace == true }
        scroller.onWhile = { [weak self] part in self?.scrolledTo(part) }
        // Nobody touches the screen while the text moves by itself: it must not go off halfway down a page.
        moving = scroller.$running.dropFirst().sink { [weak self] on in if let self { UIApplication.shared.isIdleTimerDisabled = on || self.settings.awake } }
        deviceIsDark = dark
        Task { [weak self] in
            self?.secondsPerPosition = await app.store?.secondsPerPosition()
            await self?.readContents()
        }
    }

    /// The page exists. Asking for it any sooner would lay the book out for a screen it is not on yet, and lose the place.
    fileprivate func ready() {
        turner = PageTurner(page: navigator.view, stage: host.view)
        quietUntil = Date().addingTimeInterval(2.5)
        let g = PageGestures(page: host.view)
        g.lightAllowed = { [weak self] in self.map { $0.settings.edgeLight && !$0.scrolls } ?? false }
        g.markAllowed = { [weak self] in self.map { $0.settings.swipeMark && !$0.scrolls && !$0.bars && $0.navigator.currentSelection == nil } ?? false }
        g.onLight = { [weak self] gone in self?.light(gone) }
        g.onMark = { [weak self] in self?.toggleBookmark() }
        gestures = g
        let pen = PencilWatch(page: host.view)
        pen.allowed = { [weak self] in self.map { $0.settings.pencilMarks && !$0.bars } ?? false }
        pen.onEnd = { [weak self] s in self?.drew(s) }
        pencil = pen
        scroller.page = navigator.view
        applySettings()
        drawMarks()
    }

    private static let drawn: Decoration.Style.Id = "leer"
    private var isFixed: Bool { publication.metadata.layout == .fixed }
    private var rightToLeft: Bool { navigator.presentation.readingProgression == .rtl }
    /// What the page really does: reading with VoiceOver always scrolls.
    var scrolls: Bool { navigator.presentation.scroll && !isFixed }

    private func touch(_ id: String) {
        guard let m = marks.first(where: { $0.id == id }) else { return }
        // The engine keeps such a tap to itself: it never gets as far as turning the page.
        bars = false; fresh = nil
        panel = .mark(m)
    }

    // MARK: Contents

    private func readContents() async {
        if let lists = try? await publication.positionsByReadingOrder().get() {
            var starts: [Double] = [], from = 0.0
            for l in lists { from = l.first?.locations.totalProgression ?? from; starts.append(from) }
            var out: [Part] = []
            for (i, link) in publication.readingOrder.enumerated() where i < lists.count {
                out.append(Part(href: link.url().removingFragment().string, start: starts[i], end: i + 1 < starts.count ? starts[i + 1] : 1, positions: lists[i].count))
            }
            parts = out
            total = lists.reduce(0) { $0 + $1.count }
        }
        let links = (try? await publication.tableOfContents().get()) ?? []
        var flat: [(link: Link, depth: Int)] = []
        func add(_ list: [Link], _ depth: Int) { for link in list { flat.append((link, depth)); add(link.children, depth + 1) } }
        add(links, 0)

        let starts = await beginnings(flat.map(\.link))
        var entries: [TocEntry] = [], named: [(title: String, start: Double)] = [], places: [(start: Double, link: Link)] = []
        for (i, item) in flat.enumerated() {
            let link = item.link, title = link.title ?? tr("Sin título")
            entries.append(TocEntry(id: i, title: title, depth: item.depth, start: starts[i], go: { [weak self] in self?.jump(to: link) }))
            if let s = starts[i] { named.append((title, s)); places.append((s, link)) }
        }
        chapterLinks = places
        chapters = ChapterList(named)
        toc = entries
        tocReady = true
        if let l = navigator.currentLocation { describe(l) }
    }

    /// Where each entry of the contents begins. When several point into the same file, it has to be opened to tell them apart.
    private func beginnings(_ links: [Link]) async -> [Double?] {
        var uses: [String: [(index: Int, anchor: String)]] = [:], times: [String: Int] = [:], out: [Double?] = []
        // Looked up, and not gone through once for each: a book may have a thousand files and as many chapters.
        let files = Dictionary(parts.enumerated().map { ($0.element.href, $0.offset) }) { a, _ in a }
        for (i, link) in links.enumerated() {
            let url = link.url(), href = url.removingFragment().string
            times[href, default: 0] += 1
            out.append(files[href].map { parts[$0].start })
            if let a = url.fragment { uses[href, default: []].append((i, a)) }
        }
        for (href, list) in uses {
            guard times[href, default: 0] > 1, let i = files[href], let html = try? await publication.get(publication.readingOrder[i])?.read().asString().get() else { continue }
            let part = parts[i], anchors = Set(list.map(\.anchor))
            let offsets: [String: Double] = await Task.detached(priority: .utility) { ChapterList.offsets(of: anchors, in: html) }.value
            for item in list { if let o = offsets[item.anchor] { out[item.index] = part.start + min(o, 0.9999) * (part.end - part.start) } }
        }
        return out
    }

    // MARK: Going places

    private func jump(to link: Link) {
        leave()
        bars = false
        Task { if let l = await publication.locate(link) { await visit(l) } else { say(tr("No se encuentra ese sitio en el libro")) } }
    }
    /// While a page is being loaded or turned the navigator turns requests away, so this asks until it listens. A later trip cancels it.
    @discardableResult
    private func visit(_ l: Locator) async -> Bool {
        guard publication.linkWithHREF(l.href) != nil else { return false }
        trip += 1; jumps += 1
        let mine = trip
        pending = 0; heardAt = nil
        heading = l; made = false
        pace.pause()
        turner?.settle()
        // The device is being turned: the text is about to be laid out again, and would lose the place just found.
        if let until = settlingUntil, Date() < until {
            steady = l
            try? await Task.sleep(for: .milliseconds(700))
            if mine != trip { return true }
        }
        steady = nil; settlingUntil = nil
        travel = .jumped; landed = nil
        for _ in 0..<60 {
            if await navigator.go(to: l, options: .none) {
                if mine == trip { made = true }
                // Or the voice would bring the page back to where it was.
                if voice?.playing == true { voice?.start() }
                return true
            }
            try? await Task.sleep(for: .milliseconds(50))
            if mine != trip { return true }
        }
        heading = nil
        return false
    }

    // MARK: Turning pages

    private func tapped(_ event: PointerEvent) {
        guard let t = clock.time(x: event.location.x, y: event.location.y, now: ProcessInfo.processInfo.systemUptime) else { return }
        tapped(at: event.location, t, image: (event.targetElement?.content as? ImageContentElement)?.embeddedLink)
    }
    /// The page, busy turning, sometimes says nothing of the second of two quick taps.
    private func lifted(_ t: TimeInterval, _ p: CGPoint) {
        clock.lifted(at: t, x: p.x, y: p.y)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, let was = self.turned, hypot(was.place.x - p.x, was.place.y - p.y) < 40, self.clock.claim(at: t, after: was.at) else { return }
            self.tapped(at: p, t, image: nil)
        }
    }
    private func tapped(at p: CGPoint, _ t: TimeInterval, image: Link?) {
        offered = nil; fresh = nil
        let rules = TapRun.Rules(side: settings.side, turnsPages: !scrolls, oneHand: settings.oneHand, rightToLeft: rightToLeft, doubleTap: settings.doubleTap)
        let o = taps.tap(at: t, x: p.x, y: p.y, width: navigator.view.bounds.width, barsShown: bars, rules: rules)
        if let b = o.bars {
            if b { scroller.stop() }
            bars = b
        }
        if o.turn != 0, o.bars == true { undo(-o.turn) } else if o.turn != 0 { turn(o.turn) } else if o.bars == true, let image { offer(image) }
        turned = o.turn != 0 && o.bars != true ? (t, p) : nil
    }
    /// Takes back pages just turned, if they were turned at all: at the very first there was nowhere to go.
    private func undo(_ pages: Int) {
        if !turning, ProcessInfo.processInfo.systemUptime - stuck < 0.6 { return }
        turn(-pages)
    }
    private func offer(_ link: Link) {
        Task { if let data = try? await publication.get(link)?.read().get(), bars { offered = UIImage(data: data) } }
    }
    private func pressed(_ key: Key) -> Bool {
        // The closing screen lies over the page, which must stay where it is.
        if ending { return false }
        let onward = rightToLeft ? -1 : 1
        travel = .turned
        switch key {
        case .arrowRight: turn(1)
        case .arrowLeft: turn(-1)
        // When scrolling, these move a screen at a time by themselves.
        case .space where !scrolls, .pageDown where !scrolls: turn(onward)
        case .pageUp where !scrolls: turn(-onward)
        default: return false
        }
        return true
    }

    override func turn(onward: Bool) { travel = .turned; turn(onward != rightToLeft ? 1 : -1) }
    func turn(_ n: Int) {
        if settings.haptic, !scrolls { host.tick() }
        // A key held down asks for more than can be turned, and they must not go on by themselves once it is let go.
        pending = min(8, max(-8, pending + n))
        trip += 1 // a jump still on its way would undo this
        steady = nil; settlingUntil = nil; heardAt = nil; heading = nil
        travel = .turned
        guard !turning else { return }
        turning = true
        Task {
            while pending != 0 {
                let right = pending > 0
                pending += right ? -1 : 1
                if await !turnOnce(toRight: right) { pending = 0 }
            }
            turning = false
            if voice?.playing == true { voice?.start() }
        }
    }
    private func turnOnce(toRight right: Bool) async -> Bool {
        let mine = jumps
        // A chapter still loading looks as if it had a single page, and would be skipped.
        await loaded()
        // Went elsewhere meanwhile: this page is no longer the one to turn.
        guard mine == jumps else { return false }
        let onward = right != rightToLeft
        // When several are waiting, only the last one is worth showing.
        let style: PageTurn = pending == 0 && !scrolls ? PageTurner.style(settings.turn) : .none
        turner?.hold(style)
        var moved = false
        for _ in 0..<14 {
            moved = right ? await navigator.goRight(options: .none) : await navigator.goLeft(options: .none)
            if moved || isAtEdge(onward) { break }
            try? await Task.sleep(for: .milliseconds(40))
            guard mine == jumps else { turner?.settle(); return false }
        }
        guard moved else {
            stuck = ProcessInfo.processInfo.systemUptime
            turner?.settle()
            if onward, isAtEdge(true) { scroller.stop(); finish() }
            return false
        }
        turner?.release(toRight: right, style)
        return true
    }
    /// Waits for the page on screen to have its text, though never for long.
    private func loaded() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let once = Once(c)
            Task { _ = await navigator.evaluateJavaScript("0"); once.go() }
            Task { try? await Task.sleep(for: .milliseconds(1500)); once.go() }
        }
    }
    @MainActor private final class Once {
        private var c: CheckedContinuation<Void, Never>?
        init(_ c: CheckedContinuation<Void, Never>) { self.c = c }
        func go() { c?.resume(); c = nil }
    }
    /// The very first page, or the very last.
    private func isAtEdge(_ last: Bool) -> Bool {
        guard let v = navigator.viewport, let r = last ? v.resources.last : v.resources.first,
              let edge = last ? publication.readingOrder.last : publication.readingOrder.first,
              r.href.removingFragment().string == edge.url().removingFragment().string else { return false }
        return last ? r.progression.upperBound > 0.995 : r.progression.lowerBound < 0.001
    }
    /// The pages follow the finger by themselves; this is only for swiping on past the last one.
    private func swiped(left: Bool) {
        travel = .turned
        if left != rightToLeft, !turning, isAtEdge(true) { finish() }
    }

    // MARK: Text that moves by itself

    func startScrolling() {
        bars = false
        travel = .turned
        scroller.speed = settings.scrollSpeed
        scroller.start()
    }
    private func scrollOn() async -> Bool { await turnOnce(toRight: !rightToLeft) }
    /// The navigator only says where it is once everything stops.
    private func scrolledTo(_ within: Double) { if let l = place(within) { arrived(l, end: false) } }
    private func place(_ within: Double) -> Locator? {
        guard var l = navigator.currentLocation, let p = parts.first(where: { $0.href == l.href.removingFragment().string }) else { return nil }
        let whole = p.start + within * (p.end - p.start)
        l.locations.progression = within
        l.locations.totalProgression = whole
        l.locations.position = nil
        return l
    }

    // MARK: ReadingModel

    override var view: UIViewController { host }
    override var pageIsWhole: Bool { !scrolls }
    override func refresh() { if let l = navigator.currentLocation { describe(l) } }
    override func standStill() { super.standStill(); firstSeen = navigator.currentLocation }
    override func isNearEnd(_ p: Double) -> Bool { p >= 0.99 && (total == 0 || (1 - p) * Double(total) < 3) }
    /// The same with the status bar on or off: if they changed, so would every page. The line at the foot needs its own room.
    override func margins(safe: (top: CGFloat, bottom: CGFloat)) -> (top: CGFloat, bottom: CGFloat) {
        if isFixed { return (safe.top, safe.bottom + 20) }
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        return (max(safe.top, pad ? 48 : 28), max(safe.bottom, pad ? 20 : 0) + 34)
    }
    override var step: Double { total > 0 ? 1.5 / Double(total) : 0.002 }
    override var canListen: Bool { canSpeak }
    private lazy var canSpeak = PublicationSpeechSynthesizer.canSpeak(publication: publication)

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
        Task {
            if let l = await Self.locator(location, text: text, progress: nil, in: publication) {
                if await !visit(l) { say(tr("No se encuentra ese sitio en el libro")) }
            } else if let p = Self.part(of: location), let l = await publication.locate(progression: min(max(p, 0), 0.9999)), await visit(l) {
                // Its file is no longer there: the book was changed for another copy.
                say(tr("El libro ha cambiado: este es el sitio aproximado"), for: 4)
            } else { say(tr("No se encuentra ese sitio en el libro")) }
        }
    }
    override func go(toProgress p: Double) {
        Task { if let l = await publication.locate(progression: min(max(p, 0), 0.9999)) { await visit(l) } }
    }
    override func go(toChapter c: ChapterList.Item) {
        Task { if let l = await beginning(of: c) { await visit(l) } }
    }
    private func beginning(of c: ChapterList.Item) async -> Locator? {
        if let link = chapterLinks.last(where: { $0.start == c.start })?.link, let l = await publication.locate(link) { return l }
        return await publication.locate(progression: min(c.start, 0.9999))
    }
    override func pageLabel(at p: Double) -> String {
        guard total > 0 else { return "" }
        return tr("Página \(min(total, Int(p * Double(total)) + 1)) de \(total)")
    }

    static func preferences(_ s: ReaderSettings, paper: ReaderTheme.Paper, wide: Bool) -> EPUBPreferences {
        let spaced = s.letters > 0 || s.words > 0 || s.paragraphs > 0
        let columns: ColumnCount = s.columns == .auto ? .auto : s.columns == .two && wide ? .two : .one
        return EPUBPreferences(
            backgroundColor: ReadiumNavigator.Color(rawValue: paper.background),
            columnCount: columns,
            fontFamily: s.font.isEmpty ? nil : FontFamily(rawValue: s.font),
            fontSize: s.size,
            fontWeight: s.bold ? 1.6 : nil,
            hyphens: s.hyphens ? nil : false,
            letterSpacing: s.letters > 0 ? s.letters : nil,
            lineHeight: s.spacing,
            pageMargins: s.margins,
            paragraphSpacing: s.paragraphs > 0 ? s.paragraphs : nil,
            // The engine only takes spacing and alignment from us when it may set the book's own style aside.
            publisherStyles: s.spacing == nil && s.align == .book && s.hyphens && !spaced,
            scroll: s.scroll,
            textAlign: s.align == .justified ? .justify : s.align == .left ? .left : nil,
            textColor: ReadiumNavigator.Color(rawValue: paper.text),
            theme: paper.isDark ? .dark : .light,
            wordSpacing: s.words > 0 ? s.words : nil
        )
    }
    override func applySettings() {
        guard host.isViewLoaded else { return }
        host.view.backgroundColor = UIColor(rgb: paper.background)
        voice?.rate = settings.voiceRate
        scroller.speed = settings.scrollSpeed
        if !settings.scroll { scroller.stop() }
        if let l = navigator.currentLocation { describe(l) }
        let new = Self.preferences(settings, paper: paper, wide: host.view.bounds.width >= 640)
        guard let old = applied, new != old else { return }
        applied = new
        quietUntil = Date().addingTimeInterval(2)
        // Changing only the colours moves nothing; changing how it scrolls loads the page again, at its place.
        // While the device is being turned the place is found again by other means.
        let settling = settlingUntil.map { Date() < $0 } ?? false
        if settling || old.scroll != new.scroll || Self.shape(old) == Self.shape(new) || isFixed || navigator.currentLocation == nil {
            navigator.submitPreferences(new)
            return
        }
        // Otherwise the text flows again and what was being read would end up on some other page.
        Task {
            _ = await navigator.evaluateJavaScript(Self.holdPlace)
            navigator.submitPreferences(applied ?? new)
            try? await Task.sleep(for: .milliseconds(160))
            _ = await navigator.evaluateJavaScript(scrolls ? Self.findPlaceScrolling : Self.findPlace)
        }
    }
    private static func shape(_ p: EPUBPreferences) -> EPUBPreferences {
        var q = p
        q.backgroundColor = nil; q.textColor = nil; q.theme = nil
        return q
    }
    /// Remembers the first letter in sight. Several changes in a row keep the same one, or each would slip a little.
    private static let holdPlace = """
    (function(){var x=window.scrollX,y=window.scrollY,a=window.leerSitio;if(a&&Math.abs(a.x-x)<2&&Math.abs(a.y-y)<2)return 0;
    var w=window.innerWidth,h=window.innerHeight,r=null;
    for(var j=1;j<12&&!r;j++){for(var i=1;i<9&&!r;i++){var c=document.caretRangeFromPoint(w*i/10,h*j/14);
    if(c&&c.startContainer.nodeType===3&&c.startContainer.length>0){var o=Math.min(c.startOffset,c.startContainer.length-1);c.setStart(c.startContainer,o);c.setEnd(c.startContainer,o+1);r=c}}}
    window.leerSitio=r?{r:r,x:x,y:y,t:r.getBoundingClientRect().top}:null;return 0})()
    """
    private static let findPlace = """
    (function(){var a=window.leerSitio;if(!a)return 0;var b=a.r.getBoundingClientRect(),w=window.innerWidth;if(!b.width&&!b.height)return 0;
    document.scrollingElement.scrollTo({left:Math.floor((b.left+b.width/2+window.scrollX)/w)*w,behavior:'instant'});a.x=window.scrollX;a.y=window.scrollY;return 0})()
    """
    private static let findPlaceScrolling = """
    (function(){var a=window.leerSitio;if(!a)return 0;var b=a.r.getBoundingClientRect();if(!b.width&&!b.height)return 0;
    document.scrollingElement.scrollTo({top:window.scrollY+b.top-a.t,behavior:'instant'});a.x=window.scrollX;a.y=window.scrollY;return 0})()
    """

    /// The device is being turned, or the window changes size. The place is found again once it is done, always from the same
    /// spot: turning it back and forth must not make the book slip back.
    fileprivate func resizing() {
        // On its way somewhere, that is the place to be once the device has been turned, and not the one left behind.
        // With the text moving by itself, the navigator still says where it began.
        let rolling = scroller.running ? scroller.part.flatMap { place($0) } : nil
        guard let here = heading ?? steady ?? rolling ?? navigator.currentLocation else { return }
        let jumping = heading != nil
        jumps += 1
        turner?.settle()
        steady = here
        settlingUntil = Date().addingTimeInterval(1.6)
        quietUntil = Date().addingTimeInterval(3)
        trip += 1
        let mine = trip
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard mine == trip else { return }
            let before = applied
            applySettings()
            if applied != before { try? await Task.sleep(for: .milliseconds(200)) }
            // The place of a jump has not been written down yet: it is as soon as the page says it is there.
            if jumping, mine == trip { settlingUntil = nil; travel = .jumped; landed = nil }
            for _ in 0..<20 where mine == trip {
                if await navigator.go(to: here, options: .none) { made = jumping; break }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    override func drawMarks() {
        let list = highlights
        // Only the latest list counts, however long an older one takes.
        drawing?.cancel()
        drawing = Task {
            var tints: [Decoration] = [], lines: [Decoration] = []
            for m in list {
                let name = m.location + (m.text ?? ""), known = read[name]
                guard let l = known != nil ? known : await Self.locator(m.location, text: m.text, progress: nil, in: publication) else { continue }
                read[name] = l
                if Task.isCancelled { return }
                let tint = UIColor(rgb: (m.color ?? .amarillo).rgb)
                tints.append(Decoration(id: m.id, locator: l, style: .init(id: Self.drawn, config: m.style.css((m.color ?? .amarillo).rgb))))
                if !(m.note ?? "").isEmpty { lines.append(Decoration(id: m.id, locator: l, style: .underline(tint: tint))) }
            }
            if Task.isCancelled { return }
            navigator.apply(decorations: tints, in: "subrayados")
            navigator.apply(decorations: lines, in: "notas")
        }
    }

    /// What the chapter says before the page in sight, and what the page itself says. Letter by letter where one of them begins:
    /// not a word of what comes after may slip in. The first value is for books that go from right to left, the second for text that scrolls.
    private static let sight = """
    (function(rtl,flow){var w=window.innerWidth,h=window.innerHeight,r=document.createRange(),nl=String.fromCharCode(10);
    var gaps=new RegExp('['+String.fromCharCode(9,10,13,32)+']+','g');
    function side(n,i){for(var k=i;k<n.length&&k<i+400;k++){r.setStart(n,k);r.setEnd(n,k+1);var b=r.getBoundingClientRect();
    if(!b.width&&!b.height)continue;if(flow)return b.top+b.height/2<0?-1:b.bottom>h+1?1:0;
    var x=b.left+b.width/2,s=x<0?-1:x>=w?1:0;return rtl?-s:s}return null}
    function from(n,least){var a=0,b=n.length;while(a<b){var m=(a+b)>>1,s=side(n,m);if(s===null||s>=least)b=m;else a=m+1}return a}
    var t=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT),before='',page='',block=null,n,far=0;
    while(far<300&&(n=t.nextNode())){var e=n.parentElement;if(!e||e.closest('script,style,noscript'))continue;
    var s=side(n,0);if(s===null)continue;if(s>0){far++;continue}far=0;
    var a=from(n,0),b=from(n,1),k=e.closest('p,div,li,h1,h2,h3,h4,h5,h6,blockquote,td,th,dt,dd,section,body'),sep=k!==block?nl:'';block=k;
    if(a>0){before+=sep+n.data.slice(0,a).replace(gaps,' ');sep=''}
    if(b>a)page+=sep+n.data.slice(a,b).replace(gaps,' ')}
    return [before,page]})
    """
    private func inSight() async -> (before: String, page: String)? {
        let call = Self.sight + "(\(rightToLeft && !scrolls),\(scrolls))"
        guard let r = (try? await navigator.evaluateJavaScript(call).get()) as? [String], r.count == 2 else { return nil }
        return (r[0], r[1])
    }
    override func pageText() async -> String { await inSight()?.page ?? "" }
    override func lastRead() async -> String {
        guard let here = navigator.currentLocation?.href.removingFragment().string, let now = await inSight(),
              var i = publication.readingOrder.firstIndex(where: { $0.url().removingFragment().string == here }) else { return "" }
        var before = now.before, tries = 4
        // Near the beginning of a chapter, with the end of the one before.
        while i > 0, tries > 0, before.count < 1500 {
            i -= 1; tries -= 1
            guard let html = try? await publication.get(publication.readingOrder[i])?.read().asString().get() else { continue }
            before = await Task.detached(priority: .userInitiated) { Passage.plainText(html: html) }.value + "\n" + before
        }
        return Passage.lastRead(before: before, page: now.page)
    }
    override func soFar() async -> [String] {
        // Asked for before anything else, while the page is still the one being read.
        guard let here = navigator.currentLocation?.href.removingFragment().string, let now = await inSight(),
              let current = publication.readingOrder.firstIndex(where: { $0.url().removingFragment().string == here }) else { return [] }
        var out: [String] = []
        for link in publication.readingOrder[..<current] {
            if Task.isCancelled { return [] }
            guard let html = try? await publication.get(link)?.read().asString().get() else { continue }
            out.append(await Task.detached(priority: .userInitiated) { Passage.plainText(html: html) }.value)
        }
        return out + [now.before + now.page]
    }
    override func mentions(of name: String) -> AsyncStream<Hit> {
        AsyncStream { out in
            let task = Task {
                defer { out.finish() }
                guard let here = navigator.currentLocation else { return }
                let order = publication.readingOrder.map { $0.url().removingFragment().string }
                guard let current = order.firstIndex(of: here.href.removingFragment().string) else { return }
                // Asked for before anything else, while the page is still the one being read.
                let now = await inSight(), read = now.map { $0.before + $0.page } ?? ""
                let whole = here.locations.totalProgression ?? progress
                var n = 0
                @MainActor func tell(_ before: String, _ match: String, _ after: String, _ l: Locator, _ p: Double?) {
                    let title = chapterTitle(at: p ?? whole), place = title.isEmpty ? l.title ?? "" : title
                    out.yield(Hit(id: n, before: before, match: match, after: after, place: place, go: { [weak self] in self?.leave(); self?.bars = false; Task { await self?.visit(l) } }))
                    n += 1
                }
                if current > 0, case .success(let iterator) = await publication.search(query: name) {
                    search: while !Task.isCancelled, let page = try? await iterator.next().get() {
                        for l in page.locators {
                            // From here on it has not been read, or it is this very chapter, which is looked at below.
                            guard let i = order.firstIndex(of: l.href.removingFragment().string), i < current else { break search }
                            let before = l.text.before ?? "", after = l.text.after ?? ""
                            if Passage.isWhole(before: before, after: after) { tell(String(before.suffix(60)), l.text.highlight ?? name, String(after.prefix(80)), l, l.locations.totalProgression ?? parts.first { $0.href == order[i] }?.start) }
                        }
                    }
                }
                if Task.isCancelled { return }
                for m in Passage.mentions(of: name, in: read) {
                    var l = here
                    l.text = .init(after: m.after, before: m.before, highlight: m.match)
                    l.locations.fragments = []
                    tell(m.before, m.match, m.after, l, nil)
                }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }
    override func isHere(_ m: Mark) -> Bool {
        let known: (href: String, at: Double)?
        if let k = bookmarkPlaces[m.location] { known = k } else {
            known = (try? Locator(jsonString: m.location)).flatMap { l in l.locations.progression.map { (l.href.removingFragment().string, $0) } }
            bookmarkPlaces[m.location] = .some(known)
        }
        guard let v = navigator.viewport?.resources.first, let known, known.href == v.href.removingFragment().string else { return m.location == currentPlace?.location }
        let p = known.at
        // The same page may begin at another letter since the text was made larger.
        return p >= v.progression.lowerBound - 0.0005 && (p < v.progression.upperBound - 0.0005 || p == v.progression.lowerBound)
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
                                      go: { [weak self] in self?.leave(); self?.bars = false; Task { await self?.visit(l) } }))
                        n += 1
                    }
                }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    override func close() {
        voice?.stop()
        scroller.stop()
        drawing?.cancel()
        if let p = pace.flush() { learn(p) }
        super.close()
    }
    override func finish() {
        voice?.stop()
        super.finish()
    }

    // MARK: Selected text

    /// Underlines what is selected. Its colours stay at hand for a moment, on the side of the page where they cover nothing.
    func highlightSelection() {
        let low = (navigator.currentSelection?.frame?.midY ?? 0) > navigator.view.bounds.height * 0.55
        guard let m = makeMark() else { return }
        freshOnTop = low
        offerColours(m)
    }
    /// The pencil went over some words.
    private func drew(_ samples: [PencilWatch.Sample]) {
        guard let a = samples.first?.at, let b = samples.last?.at else { return }
        Task { [weak self] in
            guard let self, await PencilText.select(from: a, to: b, in: self.host.view) else { return }
            // The page tells what is selected a little later.
            for _ in 0..<20 {
                if self.navigator.currentSelection != nil { self.highlightSelection(); return }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }
    private func makeMark() -> Mark? {
        guard let s = navigator.currentSelection, let json = Self.write(s.locator, keepText: true) else { return nil }
        navigator.clearSelection()
        let color = HighlightColor(rawValue: UserDefaults.standard.string(forKey: "color") ?? "") ?? .amarillo
        var m = Mark(bookId: book.id, location: json, label: s.locator.title ?? chapter, color: color, text: s.locator.text.highlight ?? "", note: "")
        m.style = .relleno
        for h in highlights {
            var plain = h
            plain.style = .relleno
            if plain.location == m.location { return h }
        }
        m.style = HighlightStyle(rawValue: UserDefaults.standard.string(forKey: "estilo") ?? "") ?? .relleno
        put(m)
        return m
    }
    func annotateSelection() { if let m = makeMark() { panel = .note(m) } }
    func askSelection() {
        guard let t = navigator.currentSelection?.locator.text.highlight else { return }
        navigator.clearSelection()
        whoIs(t)
    }
    func keepSelection() {
        guard let t = navigator.currentSelection?.locator.text, let word = t.highlight else { return }
        navigator.clearSelection()
        keepWord(word, before: t.before ?? "", after: t.after ?? "")
    }
    func listenSelection() {
        guard let l = navigator.currentSelection?.locator else { return }
        navigator.clearSelection()
        listen(from: l)
    }

    // MARK: Listening

    func listen(from l: Locator? = nil) {
        bars = false
        travel = .turned
        scroller.stop()
        pace.pause()
        if voice == nil {
            let v = Voice(publication: publication, navigator: navigator, book: book, rate: settings.voiceRate) { [weak self] problem in
                self?.voice = nil
                if let problem { self?.say(problem) }
            }
            v?.chapterOf = { [weak self] l in self?.fileOfChapter(l) ?? l.href.string }
            v?.onHeard = { [weak self] l in self?.heard(l) }
            v?.onEnd = { [weak self] l in self?.heardAll(l) }
            v?.onChapter = { [weak self] ahead in self?.listen(toChapterAhead: ahead) }
            voice = v
            let id = book.id, downloads = app.downloads
            Task { [weak v] in v?.cover = await downloads.cover(id, width: 480) }
        }
        voice?.start(from: l)
    }
    /// The file where the chapter of a place begins: some books cut their chapters into several.
    private func fileOfChapter(_ l: Locator) -> String {
        let href = l.href.removingFragment().string
        guard !chapters.items.isEmpty, let here = parts.firstIndex(where: { $0.href == href }) else { return href }
        let first = parts[...here].last { part in chapters.items.contains { abs($0.start - part.start) < 0.00001 } }
        return first?.href ?? href
    }
    /// With the screen locked the page does not move, but the place must not be lost.
    private func heard(_ l: Locator) {
        voice?.chapterTitle = chapterTitle(at: l.locations.totalProgression ?? progress)
        travel = .turned
        guard UIApplication.shared.applicationState != .active, let whole = l.locations.totalProgression, let json = Self.write(l) else { return }
        heardAt = l
        moved(to: json, progress: whole)
    }
    /// Listened to the last word. With the screen locked no page says so.
    private func heardAll(_ l: Locator) {
        guard let whole = l.locations.totalProgression, whole > 0.9, let json = Self.write(l) else { return }
        travel = .turned
        moved(to: json, progress: whole, end: true, sure: true)
        if UIApplication.shared.applicationState == .active { finish() }
    }
    /// The voice may have gone on, and even finished, while the page stood still.
    override func cameBack() {
        guard let l = heardAt else { return }
        heardAt = nil
        // Still speaking: the page follows on its own, and going there first would make it repeat itself.
        if voice?.playing == true { return }
        Task {
            await visit(l)
            travel = .turned
        }
    }
    func listen(toChapterAhead ahead: Bool) {
        let p = voice?.place ?? progress
        guard let c = ahead ? chapters.next(after: p) : chapters.previous(before: p, slack: step) else { return }
        Task {
            // An anchor means nothing to the voice; how far into the file it is, does.
            var l: Locator?
            if parts.contains(where: { $0.start == c.start }) {
                l = await beginning(of: c)
                l?.locations.fragments = []
                l?.locations.progression = 0
            } else {
                l = await publication.locate(progression: min(c.start, 0.9999))
            }
            if let l { voice?.start(from: l) }
        }
    }

    // MARK: Where the reader is

    private func arrived(_ l: Locator, end: Bool) {
        describe(l)
        let whole = l.locations.totalProgression ?? progress
        if voice?.playing == true { pace.pause() } else if total > 0, let p = pace.reach(whole * Double(total)) { learn(p) }
        if let json = Self.write(l) { moved(to: json, progress: whole, end: end) }
    }
    private func learn(_ p: (positions: Double, seconds: Double)) {
        Task { [weak self, app] in
            await app.store?.learnPace(positions: p.positions, seconds: p.seconds)
            let new = await app.store?.secondsPerPosition()
            self?.secondsPerPosition = new
        }
    }

    private func describe(_ l: Locator) {
        let p = l.locations.totalProgression ?? progress
        let here = chapters.index(at: p)
        chapter = here.map { chapters.items[$0].title } ?? l.title ?? ""
        let file = parts.first { $0.href == l.href.removingFragment().string }
        let end = here.map { chapters.end(of: $0) } ?? file?.end ?? p
        let size = Double(total)
        let inChapter = PaceMeter.minutes(positions: (end - p) * size, secondsPerPosition: secondsPerPosition)
        let inBook = PaceMeter.minutes(positions: (1 - p) * size, secondsPerPosition: secondsPerPosition)
        func time(_ minutes: Int) -> String { LeerCore.Format.duration(Double(minutes * 60)) }
        // It is worked out again when the bars come up, so with them away it can wait.
        if bars {
            let at = PaceMeter.end(positions: (end - p) * size, secondsPerPosition: secondsPerPosition)?.formatted(date: .omitted, time: .shortened)
            if total == 0 || inBook == 0 { remaining = "" } else if let at, inChapter > 0, inChapter < inBook { remaining = tr("Acabas el capítulo a las \(at). Quedan \(time(inBook)) de libro") } else if inChapter > 0, inChapter < inBook { remaining = tr("\(time(inChapter)) de capítulo, \(time(inBook)) de libro") } else { remaining = tr("\(time(inBook)) para acabar el libro") }
        }
        switch settings.foot {
        case .none: foot = ""
        case .percent: foot = LeerCore.Format.percent(p)
        case .pages: if let n = l.locations.position, total > 0 { foot = tr("\(n) de \(total)") } else { foot = pageLabel(at: p) }
        case .time: foot = inChapter > 0 ? tr("\(time(inChapter)) para acabar el capítulo") : ""
        case .book: foot = inBook > 0 && total > 0 ? tr("\(time(inBook)) para acabar el libro") : ""
        }
    }
}

extension EpubModel: EPUBNavigatorDelegate {
    func navigatorContentInset(_ navigator: VisualNavigator) -> UIEdgeInsets? {
        let safe = host.view.window?.safeAreaInsets ?? .zero, m = margins(safe: (safe.top, safe.bottom))
        return UIEdgeInsets(top: m.top, left: 0, bottom: m.bottom, right: 0)
    }
    func navigator(_ navigator: Navigator, locationDidChange l: Locator) {
        if let until = settlingUntil, Date() < until { describe(l); return }
        steady = nil; settlingUntil = nil
        if made { heading = nil; made = false }
        // VoiceOver, and a finger that starts on a highlight, move the pages without any touch being heard of.
        if Date() < quietUntil, travel == .none { firstSeen = l }
        if travel == .none, let f = firstSeen, f.href != l.href || f.locations.progression != l.locations.progression { travel = .turned }
        if firstSeen == nil { firstSeen = l }
        // The same after a jump: once it has landed, what moves the page is someone reading on.
        if travel == .jumped {
            if let at = landed { if Date().timeIntervalSince(at) > 1.5, Date() > quietUntil { travel = .turned } } else { landed = Date() }
        }
        arrived(l, end: isAtEdge(true))
    }
    func navigator(_ navigator: Navigator, presentError error: NavigatorError) {}
    func navigator(_ navigator: Navigator, didFailToLoadResourceAt href: RelativeURL, withError error: ReadError) { say(tr("No se puede abrir una parte de este libro")) }
    func navigator(_ navigator: Navigator, shouldNavigateToNoteAt link: Link, content: String, referrer: String?) -> Bool {
        let text = Note.text(content)
        if text.isEmpty { return true }
        panel = .footnote(text)
        return false
    }
    func navigator(_ navigator: VisualNavigator, shouldNavigateToLink link: Link) -> Bool {
        leave()
        pace.pause()
        // It is a jump like any other: a note at the end of the book must not pass for having read that far.
        travel = .jumped; landed = nil
        trip += 1; jumps += 1; pending = 0; steady = nil; settlingUntil = nil; heardAt = nil; heading = nil
        // Or the voice would bring the page back at once.
        if voice?.playing == true { voice?.toggle() }
        return true
    }
}

/// A finger that comes down and goes up without wandering. The toolkit's own gives up when the finger moves a single point,
/// and with it many quick taps are lost.
@MainActor
private final class TapObserver: InputObserving {
    private struct Touch { var at: CGPoint; var heard: TimeInterval; var wandered = false }
    private let onTap: @MainActor (PointerEvent) -> Void
    private let onDrag: @MainActor () -> Void
    private var down: [AnyHashable: Touch] = [:]
    private var several = false
    init(onTap: @escaping @MainActor (PointerEvent) -> Void, onDrag: @escaping @MainActor () -> Void) { self.onTap = onTap; self.onDrag = onDrag }

    func didReceive(_ event: PointerEvent) async -> Bool {
        let id = event.pointer.id, now = ProcessInfo.processInfo.systemUptime
        switch event.phase {
        case .down:
            // One whose end was never heard of, because it was lifted over a highlight, must not spoil the rest.
            down = down.filter { now - $0.value.heard < 0.6 }
            if down.isEmpty { several = false }
            if case .mouse(let m) = event.pointer, m.buttons.contains(.secondary) { return false }
            down[id] = Touch(at: event.location, heard: now)
            if down.count > 1 { several = true }
        case .move:
            down[id]?.heard = now
            if let t = down[id], hypot(t.at.x - event.location.x, t.at.y - event.location.y) > 12 {
                down[id]?.wandered = true
                onDrag()
            }
        case .cancel:
            // The page took the finger for itself, to follow it.
            if down.removeValue(forKey: id) != nil { onDrag() }
        case .up:
            // Not by how long it lasted: these arrive late when the device is busy, and the tap would be lost.
            guard let t = down.removeValue(forKey: id), !several, !t.wandered,
                  hypot(t.at.x - event.location.x, t.at.y - event.location.y) <= 12 else { return false }
            onTap(event)
            return true
        }
        return false
    }
    func didReceive(_ event: KeyEvent) async -> Bool { false }
}

/// Holds the page, and takes what is chosen from the menu over selected text.
final class EpubHost: UIViewController, UIGestureRecognizerDelegate {
    weak var model: EpubModel?
    var onEdgeSwipe: ((Bool) -> Void)?
    var onLift: ((TimeInterval, CGPoint) -> Void)?
    private let navigator: EPUBNavigatorViewController
    private let haptics = UIImpactFeedbackGenerator(style: .soft)
    init(navigator: EPUBNavigatorViewController) { self.navigator = navigator; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(navigator)
        navigator.view.frame = view.bounds
        navigator.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(navigator.view)
        navigator.didMove(toParent: self)
        for way in [UISwipeGestureRecognizer.Direction.left, .right] {
            let g = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            g.direction = way
            g.delegate = self
            g.cancelsTouchesInView = false
            view.addGestureRecognizer(g)
        }
        let lifts = LiftWatch()
        lifts.onLift = { [weak self] t, p in self?.onLift?(t, p) }
        lifts.delegate = self
        view.addGestureRecognizer(lifts)
        model?.ready()
    }
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        if size != view.bounds.size { model?.resizing() }
        super.viewWillTransition(to: size, with: coordinator)
    }
    private var width: CGFloat = 0
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // How many columns fit goes by this.
        if width != view.bounds.width { width = view.bounds.width; model?.applySettings() }
    }
    func tick() { haptics.impactOccurred(intensity: 0.7); haptics.prepare() }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    @objc private func swiped(_ g: UISwipeGestureRecognizer) { onEdgeSwipe?(g.direction == .left) }
    @objc func highlightSelection() { model?.highlightSelection() }
    @objc func annotateSelection() { model?.annotateSelection() }
    @objc func listenSelection() { model?.listenSelection() }
    @objc func askSelection() { model?.askSelection() }
    @objc func keepSelection() { model?.keepSelection() }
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
