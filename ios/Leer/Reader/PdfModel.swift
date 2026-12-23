import Combine
import LeerCore
import PDFKit
import PencilKit
import UIKit

@MainActor
final class PdfModel: ReadingModel {
    private enum Mode { case page, pair, scroll }

    private let document: PDFDocument
    private let host: PdfHost
    private var pdf: PDFView { host.pdf }
    /// A second copy of the book, to look through it without holding up the page.
    let desk: PdfDesk
    private var taps = TapRun()
    private var watchers: Set<AnyCancellable> = []
    private var ready = false
    private let start: Int
    private let rightToLeft: Bool
    private var mode: Mode?
    private lazy var turner = PageTurner(page: host.pdf, stage: host.view)
    /// Where the last turn leads, until the page says it is there. Without this, quick taps would count from the old page.
    private var wanted: (page: Int, until: Date)?
    /// The page before the last tap: two in a row go back to it.
    private var before: Int?
    /// That page, unless too long has gone by to be still waiting for it.
    private var asked: Int? { wanted.flatMap { Date() < $0.until ? $0.page : nil } }
    /// The page that was there when the way of showing them changed, and until when any other is only the view making up its mind.
    private var held: (page: Int, until: Date)?
    private var jumpedUntil = Date.distantPast

    private var whites: PageMargins?
    private var measuring: Task<Void, Never>?
    /// The pages as they came, to undo the trimming.
    private var uncut: [Int: CGRect] = [:]
    private var trimmed = false
    private var zoomWatch: Task<Void, Never>?
    private var resizing = false
    /// The page before the device was turned: while it turns, the view shows any other.
    private var steady: Int?
    private var resizes = 0
    /// The first page asked for has been shown.
    private var opened = false
    private var gestures: PageGestures?
    private var pencil: PencilWatch?

    /// Writing by hand on the page, which meanwhile is shown alone and whole.
    @Published private(set) var writing = false
    private lazy var writer: InkGlass = { let w = InkGlass(); w.onChange = { [weak self] in self?.wrote() }; return w }()
    private lazy var drawer = InkDrawer(folder: app.file("tinta-" + book.id.replacingOccurrences(of: "/", with: "_")).deletingPathExtension())
    private var written: Set<Int> = []
    /// The page under the canvas, and what it has, by the whole page.
    private var sheetOf: Int?
    private var onSheet = PKDrawing()
    private var savingInk: Task<Void, Never>?
    private var inked: [Int: (night: Bool, ink: PdfWriting)] = [:]
    /// The highlights of each page, once found out.
    private var spans: [Int: [Mark]]?
    private var spansOf: [Mark] = []
    private var drawing: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    /// Went to another page while the device was being turned, and it is still to be written down.
    private var owed: Travel?
    /// The highlights drawn on each page, and what they were drawn from.
    private var drawn: [Int: (marks: [Mark], turnedAround: Bool, ink: [PdfInk])] = [:]

    /// Opens the file, with its password if it needs one.
    nonisolated static func document(_ file: URL, password: String?) throws -> PDFDocument {
        guard let d = PDFDocument(url: file) else { throw OpenError.damaged }
        if d.isLocked {
            guard let password else { throw OpenError.locked }
            guard d.unlock(withPassword: password) else { throw OpenError.wrongPassword }
        }
        guard d.pageCount > 0 else { throw OpenError.damaged }
        return d
    }

    /// So that it can be handed from where it is opened to the screen. Nobody else keeps it.
    private struct Opened: @unchecked Sendable { let document: PDFDocument }
    /// The file is opened out of the way: a big one takes long enough to stop whatever is moving on the screen.
    static func open(_ file: URL, password: String?, book: Book, app: AppModel, opening: Opening, at place: String?) async throws -> PdfModel {
        let d = try await Task.detached(priority: .userInitiated) { Opened(document: try Self.document(file, password: password)) }.value
        return PdfModel(d.document, file: file, password: password, book: book, app: app, opening: opening, at: place)
    }
    private init(_ d: PDFDocument, file: URL, password: String?, book: Book, app: AppModel, opening: Opening, at place: String?) {
        document = d
        host = PdfHost()
        desk = PdfDesk(file: file, password: password)
        rightToLeft = Self.readsRightToLeft(d)
        let saved = opening.position
        if let place, case .page(let n) = Place(place) { start = min(n, d.pageCount) } else if let saved, saved.finished, saved.location.isEmpty { start = 1 } else if case .page(let n) = Place(opening.position?.location ?? "") { start = min(n, d.pageCount) } else { start = min(d.pageCount, max(1, Int((Double(d.pageCount) * (opening.position?.progress ?? 0)).rounded()))) }
        super.init(book: book, app: app, opening: opening)
        host.whenLaidOut = { [weak self] in self?.begin() }
        host.onTap = { [weak self] p in self?.tapped(p) }
        host.onSwipe = { [weak self] left in self?.swiped(left: left) }
        host.onResize = { [weak self] in self?.resized() }
        host.willResize = { [weak self] in self?.willResize() }
        host.onInk = { [weak self] id in self?.touch(id) }
        host.onLink = { [weak self] in self?.leave(label: nil); self?.jumpedUntil = Date().addingTimeInterval(0.8) }
        host.pdf.choices = [
            (tr("Subrayar"), { [weak self] in self?.highlightSelection() }),
            (tr("Nota"), { [weak self] in self?.annotateSelection() }),
            (tr("¿Quién es?"), { [weak self] in self?.askSelection() }),
            (tr("Guardar palabra"), { [weak self] in self?.keepSelection() }),
        ]
        // Its contents may be hundreds of lines, each to be looked for among the pages. The first page need not wait for them.
        reading = Task { [weak self, desk] in
            let lines = await desk.contents()
            if !Task.isCancelled { self?.take(lines) }
        }
        NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification).sink { [desk] _ in Task { await desk.rest() } }.store(in: &watchers)
    }
    private func take(_ lines: [PdfDesk.Line]) {
        let count = Double(pageCount)
        toc = lines.enumerated().map { i, l in
            TocEntry(id: i, title: l.title ?? tr("Página \(l.page)"), depth: l.depth, start: Double(l.page) / count, go: { [weak self] in self?.jump(to: String(l.page)) })
        }
        chapters = ChapterList(toc.map { ($0.title, $0.start ?? 0) })
        tocReady = true
        if opened { describe() }
    }

    private static func readsRightToLeft(_ d: PDFDocument) -> Bool {
        guard let catalog = d.documentRef?.catalog else { return false }
        var preferences: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(catalog, "ViewerPreferences", &preferences), let preferences else { return false }
        var name: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(preferences, "Direction", &name), let name else { return false }
        return String(cString: name) == "R2L"
    }

    private func begin() {
        pdf.document = document
        pdf.displaysRTL = rightToLeft
        applySettings()
        show(start)
        let g = PageGestures(page: host.view)
        g.lightAllowed = { [weak self] in self.map { $0.settings.edgeLight && $0.atRest && !$0.writing } ?? false }
        g.markAllowed = { [weak self] in self.map { $0.settings.swipeMark && $0.atRest && !$0.writing && !$0.bars && $0.pdf.currentSelection == nil } ?? false }
        g.onLight = { [weak self] gone in self?.light(gone) }
        g.onMark = { [weak self] in self?.toggleBookmark() }
        gestures = g
        written = drawer.pages
        let pen = PencilWatch(page: host.view)
        pen.allowed = { [weak self] in self.map { !$0.writing && !$0.bars } ?? false }
        pen.onEnd = { [weak self] s in self?.drew(s) }
        pencil = pen
        host.onLayout = { [weak self] in self?.placeCanvas() }
        // Scrolling settles after the first layout; only then does moving count as reading.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            if self.page != self.start, self.before == nil { self.show(self.start) }
            self.ready = true; self.opened = true
            self.describe()
            self.drawMarks()
            // Nobody has moved yet: this only starts counting the time.
            self.moved(to: String(self.page), progress: self.progress)
        }
        NotificationCenter.default.publisher(for: .PDFViewPageChanged, object: pdf).sink { [weak self] _ in
            guard let self, self.ready, !self.resizing else { return }
            // The one before may only now be saying it is there, with another already asked for.
            if let w = self.wanted, abs(w.page - self.page) > (self.mode == .pair ? 1 : 0), Date() < w.until { return }
            self.wanted = nil
            // Nobody turned these.
            if let h = self.held, Date() < h.until { if self.page == h.page { self.describe(); self.drawMarks() }; return }
            // Fingers move the pages without going through here.
            self.travel = Date() < self.jumpedUntil ? .jumped : .turned
            self.describe()
            self.moved(to: String(self.page), progress: self.progress, end: self.isAtEnd)
            self.drawMarks()
        }.store(in: &watchers)
        NotificationCenter.default.publisher(for: .PDFViewScaleChanged, object: pdf).sink { [weak self] _ in self?.zoomed() }.store(in: &watchers)
    }

    var pageCount: Int { document.pageCount }
    var page: Int { pdf.currentPage.map { document.index(for: $0) + 1 } ?? start }
    private var lastVisible: Int { pdf.visiblePages.map { document.index(for: $0) + 1 }.max() ?? page }
    /// The page, or the two of them. The view may take either for the one in front.
    private var inSight: ClosedRange<Int> {
        guard mode == .pair else { return page...page }
        let all = pdf.visiblePages.map { document.index(for: $0) + 1 } + [page]
        return (all.min() ?? page)...(all.max() ?? page)
    }
    private var isAtEnd: Bool { mode == .pair ? lastVisible >= pageCount : page >= pageCount }
    private func describe() {
        let n = page, last = mode == .pair ? max(n, lastVisible) : n
        foot = last > n ? tr("Páginas \(n) y \(last) de \(pageCount)") : tr("Página \(n) de \(pageCount)")
        progress = Double(last) / Double(pageCount)
        chapter = chapterTitle(at: progress)
    }
    private func show(_ n: Int) { if let p = document.page(at: min(max(1, n), pageCount) - 1) { pdf.go(to: p) } }

    // MARK: Turning pages

    private func tapped(_ p: CGPoint) {
        let rules = TapRun.Rules(side: settings.side, turnsPages: settings.wholePages, oneHand: settings.oneHand, rightToLeft: rightToLeft, doubleTap: settings.doubleTap)
        let o = taps.tap(at: ProcessInfo.processInfo.systemUptime, x: p.x, y: p.y, width: pdf.bounds.width, barsShown: bars, rules: rules)
        if let b = o.bars { bars = b }
        if o.turn != 0, o.bars == true {
            if let n = before { wanted = (n, Date().addingTimeInterval(0.6)); show(n) }
        } else if o.turn != 0 { turn(o.turn) }
    }
    private func turn(_ n: Int) {
        if settings.haptic { host.tick() }
        let right = n > 0, onward = right != rightToLeft
        let from = asked ?? steady ?? page
        before = from; jumpedUntil = .distantPast
        // With two at a time, the cover goes alone and then 2-3, 4-5…
        let by = mode == .pair ? 2 * abs(n) : abs(n)
        let to = onward ? from + by : from - by
        let last = mode == .pair && pageCount > 1 ? (pageCount % 2 == 0 ? pageCount : pageCount - 1) : pageCount
        if onward, from >= last { finish(); return }
        let target = min(max(1, to), last)
        guard target != from else { return }
        let style = PageTurner.style(settings.turn)
        turner.hold(style)
        wanted = (target, Date().addingTimeInterval(0.6))
        if steady != nil { steady = target; owed = .turned }
        show(target)
        turner.release(toRight: right, style)
    }
    private func swiped(left: Bool) {
        let onward = left != rightToLeft
        // One page at a time follows the finger by itself. Two do not, and a page seen close up is being moved around.
        guard atRest else { return }
        if mode == .pair { turn(left ? 1 : -1) } else if onward, isAtEnd, asked == nil { finish() }
    }

    /// A page at a time, and whole.
    private var atRest: Bool { mode != .scroll && pdf.scaleFactor <= pdf.scaleFactorForSizeToFit * 1.05 }
    override var readsLeftward: Bool { rightToLeft }
    override func turn(onward: Bool) { turn(onward != rightToLeft ? 1 : -1) }

    override var view: UIViewController { host }
    override var pageIsWhole: Bool { settings.wholePages || writing }
    /// The same as the margins inside, so that no bands show above and below.
    override var around: Int {
        let plain = settings.theme.paper(deviceIsDark: deviceIsDark)
        let margins: Int = settings.pdfTint && plain.isDark ? 0 : plain.isDark || settings.pdfTint && settings.theme == .sepia ? plain.background : 0xF2F1EE
        return Warmth.tint(margins, warmth)
    }
    /// With two pages in sight, either of them will do.
    override func isHere(_ m: Mark) -> Bool {
        guard case .page(let n) = Place(m.location) else { return false }
        return inSight.contains(n)
    }
    override func typedPlace(_ typed: String) -> (@MainActor () -> Void)? {
        guard let n = Typed.page(typed, of: pageCount) else { return nil }
        return { [weak self] in self?.jump(to: String(n)) }
    }
    override func pageText() async -> String {
        var out: [String] = []
        for n in inSight { out.append(Passage.ofPDF(before: [], page: await desk.text(n - 1)).page) }
        return out.joined(separator: "\n")
    }
    override func lastRead() async -> String {
        let here = page
        var before: [String] = [], size = 0, n = here - 1
        // Enough of them, though pages with little on them are no reason to go back through half the book.
        while n >= 1, size < 2000, here - n <= 8 {
            let t = await desk.text(n - 1)
            before.insert(t, at: 0); size += t.count; n -= 1
        }
        let t = Passage.ofPDF(before: before, page: await desk.text(here - 1))
        return Passage.lastRead(before: t.before, page: t.page)
    }
    override func soFar() async -> [String] {
        var out: [String] = []
        for i in 0..<inSight.upperBound {
            if Task.isCancelled { return [] }
            out.append(Passage.joined(await desk.text(i)))
        }
        return out
    }
    override var step: Double { 0.5 / Double(pageCount) }
    override var currentPlace: (location: String, label: String)? { (String(page), tr("Página \(page)")) }
    override func go(to location: String, text: String?) { if case .page(let n) = Place(location) { wanted = nil; before = nil; jumpedUntil = Date().addingTimeInterval(0.5); if steady != nil { steady = n; owed = .jumped }; show(n) } }
    override func go(toProgress p: Double) { go(to: String(number(at: p)), text: nil) }
    private func number(at p: Double) -> Int { min(pageCount, max(1, Int((p * Double(pageCount)).rounded()))) }
    override func pageLabel(at p: Double) -> String { tr("Página \(number(at: p)) de \(pageCount)") }
    override func leave(label: String?) { super.leave(label: label ?? tr("Volver a la página \(page)")) }

    // MARK: How it is shown

    private var fitsTwo: Bool {
        let size = host.view.bounds.size
        return UIDevice.current.userInterfaceIdiom == .pad && size.width > size.height && size.width >= 900
    }
    override func applySettings() {
        guard pdf.document != nil else { return }
        let new: Mode = writing ? .page : !settings.wholePages ? .scroll : settings.pdfPair && fitsTwo ? .pair : .page
        if new != mode {
            let here = page
            mode = new
            held = ready && !resizing && !writing ? (here, Date().addingTimeInterval(0.4)) : nil
            if new != .page { pdf.usePageViewController(false) }
            pdf.displaysAsBook = new == .pair
            pdf.displayMode = new == .page ? .singlePage : new == .pair ? .twoUp : .singlePageContinuous
            pdf.displayDirection = new == .page ? .horizontal : .vertical
            if new == .page { pdf.usePageViewController(true) }
            pdf.autoScales = true
            show(here)
            host.limits()
            if new == .scroll { zoomBack() }
            // In case the view made up its mind for another page: nobody was told.
            if held != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                    guard let self, self.mode == new, !self.resizing, self.asked == nil, self.held?.page == here else { return }
                    self.held = nil
                    if new == .pair ? !(self.page...max(self.page, self.lastVisible)).contains(here) : self.page != here { self.show(here) }
                }
            }
        }
        // The warm light goes over everything, so what lies under it keeps its own colours.
        let plain = settings.theme.paper(deviceIsDark: deviceIsDark)
        host.tint(settings.pdfTint ? (plain.isDark ? .night : settings.theme == .sepia ? .sepia : .none) : .none, background: plain, warmth: warmth)
        drawMarks()
        if settings.pdfTrim != trimmed { settings.pdfTrim ? trim() : untrim() }
    }
    private func willResize() {
        guard ready else { return }
        let mine = beginResizing()
        // In case it ends up the same size, and nothing else is heard.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.resizes == mine else { return }
            self.settled()
        }
    }
    private func settled() {
        steady = nil; resizing = false
        guard let how = owed else { return }
        owed = nil
        travel = how
        describe()
        moved(to: String(page), progress: progress, end: isAtEnd)
    }
    /// Turned again before it has settled, the page to go back to is still the first one.
    private func beginResizing() -> Int {
        if steady == nil { steady = page }
        resizing = true
        resizes += 1
        return resizes
    }
    private func resized() {
        guard ready else { return }
        let mine = beginResizing(), here = steady ?? page
        turner.settle()
        applySettings()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.resizes == mine else { return }
            if self.page != here { self.show(here) }
            if self.mode == .scroll { self.zoomBack() } else { self.pdf.autoScales = true }
            self.describe()
            self.settled()
            // While it turned any other page was in front, and the marks were drawn around that one.
            self.drawMarks()
            if self.writing, let n = self.sheetOf { self.go(toWrite: n) }
        }
    }

    // MARK: How close it was seen, for the pages in a row

    private var zoomKey: String { "zoom-\(book.id)" }
    private func zoomBack() {
        let times = UserDefaults.standard.double(forKey: zoomKey)
        guard times > 0.4, times < 7 else { return }
        pdf.scaleFactor = pdf.scaleFactorForSizeToFit * CGFloat(times)
    }
    private func zoomed() {
        guard ready, !resizing, mode == .scroll else { return }
        zoomWatch?.cancel()
        zoomWatch = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self, self.mode == .scroll, !self.resizing, self.pdf.scaleFactorForSizeToFit > 0 else { return }
            let times = Double(self.pdf.scaleFactor / self.pdf.scaleFactorForSizeToFit)
            if abs(times - 1) < 0.03 { UserDefaults.standard.removeObject(forKey: self.zoomKey) } else { UserDefaults.standard.set(times, forKey: self.zoomKey) }
        }
    }

    // MARK: White margins

    private var marginsFile: URL {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("margenes", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(book.id.replacingOccurrences(of: "/", with: "_") + ".json")
    }
    private func trim() {
        if whites == nil { whites = (try? Data(contentsOf: marginsFile)).flatMap { try? JSONDecoder().decode(PageMargins.self, from: $0) } }
        if let whites { cut(whites); return }
        guard measuring == nil else { return }
        say(tr("Midiendo los márgenes…"))
        let desk = self.desk, count = pageCount, file = marginsFile
        measuring = Task { [weak self] in
            var edges: [PageMargins.Edges?] = []
            for i in 0..<count {
                if Task.isCancelled { return }
                edges.append(await desk.edges(i))
            }
            let found = PageMargins(pages: edges)
            try? JSONEncoder().encode(found).write(to: file, options: .atomic)
            guard let self else { return }
            self.measuring = nil
            self.whites = found
            if self.settings.pdfTrim { self.cut(found) }
        }
    }
    private func cut(_ m: PageMargins) {
        guard !trimmed else { return }
        trimmed = true
        let whole = PageMargins.Edges(left: 0, top: 0, right: 0, bottom: 0)
        reshape {
            for i in 0..<self.pageCount {
                guard let e = m.trim(page: i + 1), e != whole, let p = self.document.page(at: i), p.rotation == 0 else { continue }
                let box = p.bounds(for: .cropBox)
                self.uncut[i] = box
                p.setBounds(CGRect(x: box.minX + box.width * e.left, y: box.minY + box.height * e.bottom, width: box.width * (1 - e.left - e.right), height: box.height * (1 - e.top - e.bottom)), for: .cropBox)
            }
        }
    }
    private func untrim() {
        trimmed = false
        reshape {
            for (i, box) in self.uncut { self.document.page(at: i)?.setBounds(box, for: .cropBox) }
            self.uncut = [:]
        }
    }
    /// Changes the size of the pages without losing the one being read.
    private func reshape(_ change: () -> Void) {
        // While the book is opening, the view still says it is at the cover.
        let here = asked ?? (opened ? page : start), was = ready
        ready = false
        turner.settle()
        // Pages already on screen keep the size they had, so the view lets go of all of them first.
        if mode == .page { pdf.usePageViewController(false) }
        pdf.document = nil
        change()
        pdf.document = document
        if mode == .page { pdf.usePageViewController(true) }
        pdf.layoutDocumentView()
        pdf.autoScales = true
        show(here)
        host.limits()
        if mode == .scroll { zoomBack() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            if self.page != here { self.show(here) }
            self.ready = was || self.ready
            if self.ready { self.describe() }
        }
    }

    override func close() {
        for t in [measuring, zoomWatch, drawing, reading] { t?.cancel() }
        keepWriting()
        super.close()
    }

    // MARK: Highlights

    /// The page in sight at once; those around it a moment later, when it has stopped moving: finding where the words are takes a while.
    override func drawMarks() {
        guard pdf.document != nil else { return }
        draw(within: mode == .page ? 0 : 1)
        drawing?.cancel()
        drawing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { self?.draw(within: 3) }
        }
    }
    /// The highlights by page. Each has to be read to know where it is, so not with every page that is turned.
    private func marks(on n: Int) -> [Mark] {
        if spans == nil || spansOf != highlights {
            spansOf = highlights
            var all: [Int: [Mark]] = [:]
            for m in highlights { if let s = PdfSpan(location: m.location) { all[s.page, default: []].append(m) } }
            spans = all
        }
        return spans?[n] ?? []
    }
    private func draw(within reach: Int) {
        guard pdf.document != nil else { return }
        drawWriting(within: reach)
        let around = max(1, page - reach)...min(pageCount, page + reach), turnedAround = host.isNight
        // Those left behind are cleaned when there is time.
        for n in Set(around).union(reach == 3 ? Set(drawn.keys) : []) {
            let marks = around.contains(n) ? self.marks(on: n) : []
            if let d = drawn[n] { if d.marks == marks, d.turnedAround == turnedAround { continue } } else if marks.isEmpty { continue }
            guard let p = document.page(at: n - 1) else { continue }
            for i in drawn[n]?.ink ?? [] { p.removeAnnotation(i) }
            var ink: [PdfInk] = []
            for m in marks {
                guard let s = PdfSpan(location: m.location), s.start >= 0, s.length > 0, s.start + s.length <= p.numberOfCharacters,
                      let words = p.selection(for: NSRange(location: s.start, length: s.length)) else { continue }
                for line in words.selectionsByLine() {
                    let box = line.bounds(for: p)
                    if box.width > 0.5, box.height > 0.5 { ink.append(PdfInk(m, line: box, turnedAround: turnedAround)) }
                }
            }
            for i in ink { p.addAnnotation(i) }
            drawn[n] = marks.isEmpty ? nil : (marks, turnedAround, ink)
            pdf.annotationsChanged(on: p)
        }
    }
    private func touch(_ id: String) {
        guard let m = marks.first(where: { $0.id == id }) else { return }
        bars = false; fresh = nil
        panel = .mark(m)
    }

    /// What is selected on one page, as a stretch of its text.
    private func stretch(_ s: PDFSelection, _ p: PDFPage) -> (range: NSRange, text: String)? {
        var whole: NSRange?
        for i in 0..<s.numberOfTextRanges(on: p) {
            let r = s.range(at: i, on: p)
            if r.location != NSNotFound, r.length > 0 { whole = whole.map { NSUnionRange($0, r) } ?? r }
        }
        guard let whole, let all = p.string as NSString?, NSMaxRange(whole) <= all.length else { return nil }
        let text = Passage.joined(all.substring(with: whole))
        return text.isEmpty ? nil : (whole, text)
    }
    /// A highlight belongs to one page: a selection over two makes two.
    private func makeMarks() -> [Mark] {
        guard let s = pdf.currentSelection else { return [] }
        let color = HighlightColor(rawValue: UserDefaults.standard.string(forKey: "color") ?? "") ?? .amarillo
        let style = HighlightStyle(rawValue: UserDefaults.standard.string(forKey: "estilo") ?? "") ?? .relleno
        var out: [Mark] = []
        for p in s.pages {
            guard let (range, text) = stretch(s, p) else { continue }
            let n = document.index(for: p) + 1, span = PdfSpan(page: n, start: range.location, length: range.length)
            if let same = highlights.first(where: { PdfSpan(location: $0.location) == span }) { out.append(same); continue }
            let title = chapterTitle(at: Double(n) / Double(pageCount))
            var m = Mark(bookId: book.id, location: span.location, label: title.isEmpty ? tr("Página \(n)") : title, color: color, text: text, note: "")
            m.style = style
            put(m)
            out.append(m)
        }
        pdf.clearSelection()
        return out
    }
    private func highlightSelection() {
        guard let s = pdf.currentSelection, let p = s.pages.last else { return }
        freshOnTop = pdf.convert(s.bounds(for: p), from: p).midY > pdf.bounds.height * 0.55
        if let m = makeMarks().last { offerColours(m) }
    }
    private func annotateSelection() { if let m = makeMarks().first { panel = .note(m) } }
    private func askSelection() {
        guard let t = pdf.currentSelection?.string else { return }
        pdf.clearSelection()
        whoIs(Passage.joined(t))
    }
    private func keepSelection() {
        guard let s = pdf.currentSelection, let p = s.pages.first, let (range, word) = stretch(s, p), let all = p.string as NSString? else { return }
        let from = max(0, range.location - 300), end = NSMaxRange(range)
        let before = all.substring(with: all.rangeOfComposedCharacterSequences(for: NSRange(location: from, length: range.location - from)))
        let after = all.substring(with: all.rangeOfComposedCharacterSequences(for: NSRange(location: end, length: min(300, all.length - end))))
        pdf.clearSelection()
        keepWord(word, before: before, after: after)
    }

    // MARK: The pencil

    /// Something drawn over the page: it writes there or, if that is what was chosen, highlights the words it went over.
    private func drew(_ samples: [PencilWatch.Sample]) {
        guard let a = samples.first?.at, let b = samples.last?.at, let p = pdf.page(for: host.view.convert(a, to: pdf), nearest: true) else { return }
        if settings.pencilWrites {
            let n = document.index(for: p) + 1, box = pdf.convert(p.bounds(for: .cropBox), from: p), fit = sheet(p).onto(width: Double(box.width))
            var first: PKStroke?
            if let s = InkGlass.stroke(samples) {
                first = PKDrawing(strokes: [s]).transformed(using: CGAffineTransform(translationX: -box.minX, y: -box.minY).concatenating(fit.back.transform)).strokes.first
            }
            write(on: n, first: first)
        } else if let words = p.selection(from: pdf.convert(host.view.convert(a, to: pdf), to: p), to: pdf.convert(host.view.convert(b, to: pdf), to: p)), !(words.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pdf.currentSelection = words
            highlightSelection()
        }
    }
    private func sheet(_ p: PDFPage) -> Sheet { Sheet(p, full: uncut[document.index(for: p)]) }

    func write(on n: Int? = nil, first: PKStroke? = nil) {
        guard !writing else { return }
        let here = n ?? page
        bars = false; fresh = nil; pdf.clearSelection()
        writing = true
        // Around the canvas the page would still turn under the fingers, and what is written would go to another one.
        pdf.isUserInteractionEnabled = false
        turner.settle()
        applySettings()
        pdf.autoScales = true
        load(here)
        if let first { onSheet.strokes.append(first); wroteNow() }
        host.cover(with: writer.canvas)
        go(toWrite: here)
        writer.show(true, night: host.isNight)
    }
    func write(ahead: Bool) {
        guard writing else { return }
        keepInk()
        let n = min(pageCount, max(1, (sheetOf ?? page) + (ahead ? 1 : -1)))
        load(n)
        go(toWrite: n)
    }
    func stopWriting() {
        guard writing else { return }
        let here = sheetOf ?? page
        keepInk()
        writer.show(false, night: host.isNight)
        writer.canvas.removeFromSuperview()
        writing = false; sheetOf = nil
        drawer.flush()
        pdf.isUserInteractionEnabled = true
        applySettings()
        show(here)
        drawMarks()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in guard let self, !self.writing else { return }; if self.page != here { self.show(here) }; self.describe() }
    }
    func undoWriting() { writer.canvas.undoManager?.undo() }
    func redoWriting() { writer.canvas.undoManager?.redo() }

    private func load(_ n: Int) {
        sheetOf = n
        writer.used = false
        onSheet = drawer.load(n) ?? PKDrawing()
        writer.canvas.undoManager?.removeAllActions()
        writer.canvas.isHidden = true
        writer.canvas.frame = .zero
        drawMarks()
    }
    /// The page takes a moment to be where it will stay: the canvas goes with it.
    private func go(toWrite n: Int) {
        wanted = nil; before = nil
        show(n)
        for wait in [0.05, 0.3, 0.7] {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, self.writing, self.sheetOf == n else { return }
                if self.page != n { self.show(n) }
                self.placeCanvas()
            }
        }
    }
    private func placeCanvas() {
        guard writing, let n = sheetOf, page == n, let p = document.page(at: n - 1) else { return }
        let box: CGRect = host.view.convert(pdf.convert(p.bounds(for: .cropBox), from: p), from: pdf), canvas = writer.canvas
        guard box.width > 1, canvas.isHidden || abs(box.minX - canvas.frame.minX) + abs(box.minY - canvas.frame.minY) + abs(box.width - canvas.frame.width) > 0.5 else { return }
        canvas.frame = box
        canvas.contentSize = box.size
        writer.put(onSheet.transformed(using: sheet(p).onto(width: Double(box.width)).transform))
        canvas.isHidden = false
        canvas.becomeFirstResponder()
    }
    /// Kept shortly after each stroke: the device may be put away at any moment.
    private func wrote() {
        guard let n = sheetOf, let p = document.page(at: n - 1), writer.canvas.frame.width > 1 else { return }
        onSheet = writer.canvas.drawing.transformed(using: sheet(p).onto(width: Double(writer.canvas.frame.width)).back.transform)
        wroteNow()
    }
    private func wroteNow() {
        savingInk?.cancel()
        savingInk = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { self?.keepInk() }
        }
    }
    override func keepWriting() {
        guard writing else { return }
        keepInk()
        drawer.flush()
    }
    private func keepInk() {
        guard let n = sheetOf else { return }
        // The canvas tells of a stroke a little after it ends, and by then there may be another page under it.
        if writer.used, !writer.canvas.isHidden { wrote() }
        guard savingInk != nil else { return }
        savingInk?.cancel(); savingInk = nil
        drawer.save(onSheet, page: n) { [weak self] in self?.say(tr("No se ha podido guardar. Puede que no quede espacio en el dispositivo.")) }
        if onSheet.strokes.isEmpty { written.remove(n) } else { written.insert(n) }
        if let old = inked.removeValue(forKey: n) { document.page(at: n - 1)?.removeAnnotation(old.ink) }
    }
    /// What was written on the pages around, as part of them. The one being written on has it on the canvas.
    private func drawWriting(within reach: Int) {
        let near = written.filter { abs($0 - page) <= 2 && !(writing && $0 == sheetOf) }, night = host.isNight
        for (n, old) in inked where !near.contains(n) || old.night != night {
            guard let p = document.page(at: n - 1) else { continue }
            p.removeAnnotation(old.ink); inked[n] = nil
            pdf.annotationsChanged(on: p)
        }
        for n in near where inked[n] == nil && abs(n - page) <= reach {
            guard let p = document.page(at: n - 1), let d = drawer.load(n), let ink = PdfWriting(d, sheet: sheet(p), full: uncut[n - 1] ?? p.bounds(for: .cropBox), turned: p.rotation, night: night) else { continue }
            p.addAnnotation(ink)
            inked[n] = (night, ink)
            pdf.annotationsChanged(on: p)
        }
    }

    override func mentions(of name: String) -> AsyncStream<Hit> {
        AsyncStream { out in
            let desk = self.desk, last = inSight.upperBound
            let task = Task { [weak self] in
                defer { out.finish() }
                var n = 0
                for i in 0..<last {
                    if Task.isCancelled { return }
                    let number = i + 1
                    for m in await desk.mentions(of: name, in: i) {
                        out.yield(Hit(id: n, before: m.before, match: m.match, after: m.after, place: tr("Página \(number)"), go: { [weak self] in self?.jump(to: String(number)) }))
                        n += 1
                    }
                }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    override func results(for query: String) -> AsyncStream<Hit> {
        AsyncStream { out in
            let desk = self.desk, count = pageCount
            let task = Task { [weak self] in
                defer { out.finish() }
                var n = 0
                for i in 0..<count {
                    if Task.isCancelled { return }
                    let number = i + 1
                    for f in await desk.find(query, in: i) {
                        out.yield(Hit(id: n, before: f.before, match: f.match, after: f.after, place: tr("Página \(number)"), go: { [weak self] in self?.jump(to: String(number)) }))
                        n += 1
                    }
                }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }
}

/// Looks through a PDF away from the screen: small pictures of its pages, their margins, and what they say.
actor PdfDesk {
    struct Found: Sendable { let before: String, match: String, after: String }
    /// A line of the contents, and the page it leads to.
    struct Line: Sendable { let title: String?, depth: Int, page: Int }
    private let file: URL
    private let password: String?
    private var document: PDFDocument?
    /// Pages asked for since it was opened.
    private var worn = 0
    init(file: URL, password: String?) { self.file = file; self.password = password }

    /// A document keeps every page it has ever given. Looking through a whole book would leave all of it in memory, so now and then it is opened anew.
    private func open() -> PDFDocument? {
        if let document, worn < 150 { return document }
        if let d = PDFDocument(url: file), !d.isLocked || password.map({ d.unlock(withPassword: $0) }) ?? false { document = d; worn = 0 }
        return document
    }
    private func page(_ i: Int) -> PDFPage? { worn += 1; return open()?.page(at: i) }
    /// Lets go of everything until it is asked for something.
    func rest() { document = nil; worn = 0 }

    func contents() -> [Line] {
        guard let d = open(), let root = d.outlineRoot else { return [] }
        var out: [Line] = []
        func add(_ o: PDFOutline, _ depth: Int) {
            for i in 0..<o.numberOfChildren {
                guard let c = o.child(at: i) else { continue }
                if let page = (c.destination ?? (c.action as? PDFActionGoTo)?.destination)?.page { out.append(Line(title: c.label, depth: depth, page: d.index(for: page) + 1)) }
                add(c, depth + 1)
            }
        }
        add(root, 0)
        // It has asked for as many pages as lines there are.
        worn += out.count
        return out
    }

    func picture(_ i: Int, size: CGSize) -> UIImage? {
        // Gone by in a hurry: by the time its turn comes, nobody is looking at it.
        if Task.isCancelled { return nil }
        return autoreleasepool { page(i)?.thumbnail(of: size, for: .cropBox) }
    }

    func edges(_ i: Int) -> PageMargins.Edges? { autoreleasepool { margins(i) } }
    private func margins(_ i: Int) -> PageMargins.Edges? {
        // One that lies on its side is left as it is.
        let whole = PageMargins.Edges(left: 0, top: 0, right: 0, bottom: 0)
        guard let page = self.page(i), page.rotation == 0 else { return whole }
        let box = page.bounds(for: .cropBox)
        guard box.width > 10, box.height > 10 else { return whole }
        let width = 220, height = max(1, Int(220 * box.height / box.width))
        guard height < 2000, let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return whole }
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: width, height: height))
        c.scaleBy(x: CGFloat(width) / box.width, y: CGFloat(height) / box.height)
        page.draw(with: .cropBox, to: c)
        guard let data = c.data else { return whole }
        let bytes = UnsafeBufferPointer<UInt8>(start: data.assumingMemoryBound(to: UInt8.self), count: width * height)
        return PageMargins.edges(pixels: Array(bytes), width: width, height: height)
    }

    func text(_ i: Int) -> String { autoreleasepool { page(i)?.string ?? "" } }
    func mentions(of name: String, in i: Int) -> [Passage.Mention] { Passage.mentions(of: name, in: Passage.joined(text(i))) }

    func find(_ query: String, in i: Int) -> [Found] {
        let text = self.text(i)
        func clean(_ s: Substring) -> String { s.replacingOccurrences(of: "\n", with: " ") }
        var out: [Found] = [], from = text.startIndex
        while from < text.endIndex, let r = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: from..<text.endIndex), !r.isEmpty {
            out.append(Found(before: clean(text[..<r.lowerBound].suffix(50)), match: clean(text[r]), after: clean(text[r.upperBound...].prefix(70))))
            from = r.upperBound
        }
        return out
    }
}

final class PdfHost: UIViewController, UIGestureRecognizerDelegate {
    enum Tint { case none, night, sepia }
    let pdf = PdfPages()
    private let filter = UIView()
    private let warm = UIView()
    private let haptics = UIImpactFeedbackGenerator(style: .soft)
    private var size = CGSize.zero
    var whenLaidOut: (() -> Void)?
    var onTap: ((CGPoint) -> Void)?
    var onSwipe: ((Bool) -> Void)?
    var onResize: (() -> Void)?
    var willResize: (() -> Void)?
    /// A highlight was touched, and which.
    var onInk: ((String) -> Void)?
    var onLayout: (() -> Void)?
    /// A link is about to lead to another page.
    var onLink: (() -> Void)?
    private(set) var isNight = false

    override func viewDidLoad() {
        super.viewDidLoad()
        pdf.frame = view.bounds
        pdf.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pdf.autoScales = true
        pdf.pageShadowsEnabled = false
        view.addSubview(pdf)
        for v in [filter, warm] {
            v.frame = view.bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            v.isUserInteractionEnabled = false
            v.isHidden = true
            view.addSubview(v)
        }
        warm.layer.compositingFilter = "multiplyBlendMode"
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.delegate = self
        pdf.addGestureRecognizer(tap)
        for way in [UISwipeGestureRecognizer.Direction.left, .right] {
            let g = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            g.direction = way
            g.delegate = self
            g.cancelsTouchesInView = false
            pdf.addGestureRecognizer(g)
        }
    }
    override func viewWillTransition(to new: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        if new != view.bounds.size { willResize?() }
        super.viewWillTransition(to: new, with: coordinator)
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard view.bounds.width > 0 else { return }
        whenLaidOut?()
        whenLaidOut = nil
        limits()
        onLayout?()
        guard size != view.bounds.size else { return }
        let first = size == .zero
        size = view.bounds.size
        if !first { onResize?() }
    }
    func limits() {
        let fit: CGFloat = pdf.scaleFactorForSizeToFit
        guard fit > 0 else { return }
        pdf.minScaleFactor = fit * 0.5
        pdf.maxScaleFactor = fit * 6
    }
    /// Over the night filter too, so that the ink keeps its colours.
    func cover(with v: UIView) { view.addSubview(v) }
    func tick() { haptics.impactOccurred(intensity: 0.7); haptics.prepare() }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    @objc private func swiped(_ g: UISwipeGestureRecognizer) { onSwipe?(g.direction == .left) }
    /// What is written by hand lets touches through to what lies under it.
    /// Where two highlights cross, the shorter one: under a longer one it could never be reached.
    private static func touched(_ page: PDFPage, _ p: CGPoint) -> PDFAnnotation? {
        let all = page.annotations.filter { !($0 is PdfWriting) && $0.bounds.contains(p) }
        let inks: [PdfInk] = all.compactMap { $0 as? PdfInk }
        if let least = inks.min(by: { $0.length < $1.length }) { return least }
        return all.last
    }
    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: pdf)
        // The first tap only lets go of what was selected.
        if !(pdf.currentSelection?.string ?? "").isEmpty { pdf.clearSelection(); return }
        if let page = pdf.page(for: p, nearest: false), let a = Self.touched(page, pdf.convert(p, to: page)) {
            if let ink = a as? PdfInk { onInk?(ink.markId); return }
            // A link in the page takes the tap for itself.
            if a.type == "Link" {
                if a.destination != nil || a.action is PDFActionGoTo { onLink?() }
                return
            }
        }
        onTap?(p)
    }
    func tint(_ t: Tint, background: ReaderTheme.Paper, warmth: Double) {
        isNight = t == .night
        filter.isHidden = t == .none
        filter.layer.compositingFilter = t == .night ? "differenceBlendMode" : t == .sepia ? "multiplyBlendMode" : nil
        filter.backgroundColor = t == .sepia ? UIColor(rgb: background.background) : .white
        warm.isHidden = warmth <= 0
        warm.backgroundColor = UIColor(rgb: Warmth.tint(0xFFFFFF, warmth))
        pdf.pageBreakMargins = UIEdgeInsets(top: 4, left: 0, bottom: 4, right: 0)
        // Under the night filter everything is turned around, the margins too.
        pdf.backgroundColor = t == .none ? UIColor(rgb: background.isDark ? background.background : 0xF2F1EE) : .white
        view.backgroundColor = pdf.backgroundColor
    }
}
