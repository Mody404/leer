import Combine
import LeerCore
import PDFKit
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
    private var jumpedUntil = Date.distantPast

    private var whites: PageMargins?
    private var measuring: Task<Void, Never>?
    /// The pages as they came, to undo the trimming.
    private var uncut: [Int: CGRect] = [:]
    private var trimmed = false
    private var zoomWatch: Task<Void, Never>?
    private var resizing = false

    /// Opens the file, with its password if it needs one.
    static func document(_ file: URL, password: String?) throws -> PDFDocument {
        guard let d = PDFDocument(url: file) else { throw OpenError.damaged }
        if d.isLocked {
            guard let password else { throw OpenError.locked }
            guard d.unlock(withPassword: password) else { throw OpenError.wrongPassword }
        }
        guard d.pageCount > 0 else { throw OpenError.damaged }
        return d
    }

    init(file: URL, password: String?, book: Book, app: AppModel, opening: Opening, at place: String?) throws {
        let d = try Self.document(file, password: password)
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
        var entries: [TocEntry] = [], named: [(title: String, start: Double)] = []
        let count = Double(d.pageCount)
        func add(_ o: PDFOutline, _ depth: Int) {
            for i in 0..<o.numberOfChildren {
                guard let c = o.child(at: i) else { continue }
                if let page = (c.destination ?? (c.action as? PDFActionGoTo)?.destination)?.page {
                    let n = d.index(for: page) + 1, title = c.label ?? "Página \(n)"
                    entries.append(TocEntry(id: entries.count, title: title, depth: depth, start: Double(n) / count, go: { [weak self] in self?.jump(to: String(n)) }))
                    named.append((title, Double(n) / count))
                }
                add(c, depth + 1)
            }
        }
        if let root = d.outlineRoot { add(root, 0) }
        toc = entries
        chapters = ChapterList(named)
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
        // Scrolling settles after the first layout; only then does moving count as reading.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            if self.page != self.start { self.show(self.start) }
            self.ready = true
            self.describe()
            // Nobody has moved yet: this only starts counting the time.
            self.moved(to: String(self.page), progress: self.progress)
        }
        NotificationCenter.default.publisher(for: .PDFViewPageChanged, object: pdf).sink { [weak self] _ in
            guard let self, self.ready, !self.resizing else { return }
            self.wanted = nil
            // Fingers move the pages without going through here.
            self.travel = Date() < self.jumpedUntil ? .jumped : .turned
            self.describe()
            self.moved(to: String(self.page), progress: self.progress, end: self.isAtEnd)
        }.store(in: &watchers)
        NotificationCenter.default.publisher(for: .PDFViewScaleChanged, object: pdf).sink { [weak self] _ in self?.zoomed() }.store(in: &watchers)
    }

    var pageCount: Int { document.pageCount }
    var page: Int { pdf.currentPage.map { document.index(for: $0) + 1 } ?? start }
    private var lastVisible: Int { pdf.visiblePages.map { document.index(for: $0) + 1 }.max() ?? page }
    private var isAtEnd: Bool { mode == .pair ? lastVisible >= pageCount : page >= pageCount }
    private func describe() {
        let n = page, last = mode == .pair ? max(n, lastVisible) : n
        foot = last > n ? "Páginas \(n) y \(last) de \(pageCount)" : "Página \(n) de \(pageCount)"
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
        let from: Int
        if let w = wanted, Date() < w.until { from = w.page } else { from = page }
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
        show(target)
        turner.release(toRight: right, style)
    }
    private func swiped(left: Bool) {
        let onward = left != rightToLeft
        // One page at a time follows the finger by itself. Two do not, and a page seen close up is being moved around.
        guard mode != .scroll, pdf.scaleFactor <= pdf.scaleFactorForSizeToFit * 1.05 else { return }
        if mode == .pair { turn(left ? 1 : -1) } else if onward, isAtEnd, wanted == nil { finish() }
    }

    override var view: UIViewController { host }
    override var pageIsWhole: Bool { settings.wholePages }
    override var step: Double { 0.5 / Double(pageCount) }
    override var currentPlace: (location: String, label: String)? { (String(page), "Página \(page)") }
    override func go(to location: String, text: String?) { if case .page(let n) = Place(location) { wanted = nil; before = nil; jumpedUntil = Date().addingTimeInterval(0.5); show(n) } }
    override func go(toProgress p: Double) { go(to: String(number(at: p)), text: nil) }
    private func number(at p: Double) -> Int { min(pageCount, max(1, Int((p * Double(pageCount)).rounded()))) }
    override func pageLabel(at p: Double) -> String { "Página \(number(at: p)) de \(pageCount)" }
    override func leave(label: String?) { super.leave(label: label ?? "Volver a la página \(page)") }

    // MARK: How it is shown

    private var fitsTwo: Bool {
        let size = host.view.bounds.size
        return UIDevice.current.userInterfaceIdiom == .pad && size.width > size.height && size.width >= 900
    }
    override func applySettings() {
        guard pdf.document != nil else { return }
        let new: Mode = !settings.wholePages ? .scroll : settings.pdfPair && fitsTwo ? .pair : .page
        if new != mode {
            let here = page
            mode = new
            if new != .page { pdf.usePageViewController(false) }
            pdf.displaysAsBook = new == .pair
            pdf.displayMode = new == .page ? .singlePage : new == .pair ? .twoUp : .singlePageContinuous
            pdf.displayDirection = new == .page ? .horizontal : .vertical
            if new == .page { pdf.usePageViewController(true) }
            pdf.autoScales = true
            show(here)
            host.limits()
            if new == .scroll { zoomBack() }
        }
        // The warm light goes over everything, so what lies under it keeps its own colours.
        let plain = settings.theme.paper(deviceIsDark: deviceIsDark)
        host.tint(settings.pdfTint ? (plain.isDark ? .night : settings.theme == .sepia ? .sepia : .none) : .none, background: plain, warmth: warmth)
        if settings.pdfTrim != trimmed { settings.pdfTrim ? trim() : untrim() }
    }
    private func resized() {
        guard ready, !resizing else { return }
        resizing = true
        let here = page
        turner.settle()
        applySettings()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            if self.page != here { self.show(here) }
            if self.mode == .scroll { self.zoomBack() } else { self.pdf.autoScales = true }
            self.describe()
            self.resizing = false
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
        say("Midiendo los márgenes…")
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
        let here = page, was = ready
        ready = false
        change()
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
        measuring?.cancel()
        super.close()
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
                        out.yield(Hit(id: n, before: f.before, match: f.match, after: f.after, place: "Página \(number)", go: { [weak self] in self?.jump(to: String(number)) }))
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
    private let file: URL
    private let password: String?
    private lazy var document: PDFDocument? = {
        let d = PDFDocument(url: file)
        if let d, d.isLocked, let password { _ = d.unlock(withPassword: password) }
        return d
    }()
    init(file: URL, password: String?) { self.file = file; self.password = password }

    func picture(_ i: Int, size: CGSize) -> UIImage? { document?.page(at: i)?.thumbnail(of: size, for: .cropBox) }

    func edges(_ i: Int) -> PageMargins.Edges? {
        // One that lies on its side is left as it is.
        let whole = PageMargins.Edges(left: 0, top: 0, right: 0, bottom: 0)
        guard let page = document?.page(at: i), page.rotation == 0 else { return whole }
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

    func find(_ query: String, in i: Int) -> [Found] {
        guard let text = document?.page(at: i)?.string else { return [] }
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
    let pdf = PDFView()
    private let filter = UIView()
    private let warm = UIView()
    private let haptics = UIImpactFeedbackGenerator(style: .soft)
    private var size = CGSize.zero
    var whenLaidOut: (() -> Void)?
    var onTap: ((CGPoint) -> Void)?
    var onSwipe: ((Bool) -> Void)?
    var onResize: (() -> Void)?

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
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard view.bounds.width > 0 else { return }
        whenLaidOut?()
        whenLaidOut = nil
        limits()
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
    func tick() { haptics.impactOccurred(intensity: 0.7); haptics.prepare() }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    @objc private func swiped(_ g: UISwipeGestureRecognizer) { onSwipe?(g.direction == .left) }
    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: pdf)
        // A link in the page takes the tap for itself.
        if let page = pdf.page(for: p, nearest: false), let a = page.annotation(at: pdf.convert(p, to: page)), a.type == "Link" { return }
        onTap?(p)
    }
    func tint(_ t: Tint, background: ReaderTheme.Paper, warmth: Double) {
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
