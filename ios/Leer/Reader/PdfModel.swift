import Combine
import LeerCore
import PDFKit
import UIKit

@MainActor
final class PdfModel: ReadingModel {
    private let document: PDFDocument
    private let host: PdfHost
    private var pdf: PDFView { host.pdf }
    private var taps = Taps()
    private var watchers: Set<AnyCancellable> = []
    private var ready = false
    private let start: Int

    init(file: URL, book: Book, app: AppModel, opening: Opening) throws {
        guard let d = PDFDocument(url: file), d.pageCount > 0, !d.isLocked else { throw OpenError.damaged }
        document = d
        host = PdfHost()
        if case .page(let n) = Place(opening.position?.location ?? "") { start = min(n, d.pageCount) } else { start = min(d.pageCount, max(1, Int((Double(d.pageCount) * (opening.position?.progress ?? 0)).rounded()))) }
        super.init(book: book, app: app, opening: opening)
        host.whenLaidOut = { [weak self] in self?.begin() }
        host.onTap = { [weak self] p in self?.tapped(p) }
        var entries: [TocEntry] = []
        func add(_ o: PDFOutline, _ depth: Int) {
            for i in 0..<o.numberOfChildren {
                guard let c = o.child(at: i) else { continue }
                if let page = (c.destination ?? (c.action as? PDFActionGoTo)?.destination)?.page {
                    let n = d.index(for: page) + 1
                    entries.append(TocEntry(id: entries.count, title: c.label ?? "Página \(n)", depth: depth, go: { [weak self] in self?.jump(to: String(n)) }))
                }
                add(c, depth + 1)
            }
        }
        if let root = d.outlineRoot { add(root, 0) }
        toc = entries
    }

    private func begin() {
        pdf.document = document
        applySettings()
        if let p = document.page(at: start - 1) { pdf.go(to: p) }
        // Scrolling settles after the first layout; only then does moving count as reading.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            if self.page != self.start, let p = self.document.page(at: self.start - 1) { self.pdf.go(to: p) }
            self.ready = true
            self.describe()
        }
        NotificationCenter.default.publisher(for: .PDFViewPageChanged, object: pdf).sink { [weak self] _ in
            guard let self, self.ready else { return }
            self.describe()
            self.moved(to: String(self.page), progress: Double(self.page) / Double(self.document.pageCount))
        }.store(in: &watchers)
    }

    var pageCount: Int { document.pageCount }
    var page: Int { pdf.currentPage.map { document.index(for: $0) + 1 } ?? start }
    private func describe() { foot = "Página \(page) de \(document.pageCount)"; progress = Double(page) / Double(document.pageCount) }

    private func tapped(_ p: CGPoint) {
        switch taps.tap(at: ProcessInfo.processInfo.systemUptime, x: p.x, y: p.y, width: pdf.bounds.width, barsShown: bars, turnsPages: settings.wholePages, oneHand: settings.oneHand) {
        case .showBars: bars = true
        case .hideBars: bars = false
        case .turnLeft: pdf.goToPreviousPage(nil)
        case .turnRight: pdf.goToNextPage(nil)
        case .undoAndShowBars: pdf.goBack(nil); bars = true
        }
    }

    override var view: UIViewController { host }
    override var pageIsWhole: Bool { settings.wholePages }
    override var currentPlace: (location: String, label: String)? { (String(page), "Página \(page)") }
    override func go(to location: String, text: String?) { if case .page(let n) = Place(location), let p = document.page(at: n - 1) { pdf.go(to: p) } }
    override func go(toProgress p: Double) { jumpKeepingBars(max(1, Int((p * Double(document.pageCount)).rounded()))) }
    private func jumpKeepingBars(_ n: Int) {
        let from = page
        leaving(from: "Volver a la página \(from)") { [weak self] in self?.go(to: String(from), text: nil) }
        go(to: String(n), text: nil)
    }
    override func jump(to location: String, text: String? = nil) {
        guard case .page(let n) = Place(location) else { return }
        bars = false
        jumpKeepingBars(n)
    }

    override func applySettings() {
        guard pdf.document != nil else { return }
        let here = pdf.currentDestination, paged = settings.wholePages
        let mode: PDFDisplayMode = paged ? .singlePage : .singlePageContinuous
        if pdf.displayMode != mode {
            pdf.displayMode = mode
            pdf.displayDirection = paged ? .horizontal : .vertical
            pdf.usePageViewController(paged)
            pdf.autoScales = true
            if let here { pdf.go(to: here) }
        }
        host.tint(settings.pdfTint ? (paper.isDark ? .night : settings.theme == .sepia ? .sepia : .none) : .none, background: paper)
    }

    override func results(for query: String) -> AsyncStream<Hit> {
        AsyncStream { out in
            let document = self.document
            let task = Task.detached(priority: .userInitiated) {
                defer { out.finish() }
                var n = 0
                for i in 0..<document.pageCount {
                    if Task.isCancelled { return }
                    guard let text = document.page(at: i)?.string else { continue }
                    var from = text.startIndex
                    while let r = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: from..<text.endIndex) {
                        let clean = { (s: Substring) in s.replacingOccurrences(of: "\n", with: " ") }
                        let page = i + 1
                        out.yield(Hit(id: n, before: clean(text[..<r.lowerBound].suffix(50)), match: clean(text[r]), after: clean(text[r.upperBound...].prefix(70)), place: "Página \(page)", go: { [weak self] in self?.jump(to: String(page)) }))
                        n += 1
                        from = r.upperBound
                    }
                }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }
}

final class PdfHost: UIViewController, UIGestureRecognizerDelegate {
    enum Tint { case none, night, sepia }
    let pdf = PDFView()
    private let filter = UIView()
    var whenLaidOut: (() -> Void)?
    var onTap: ((CGPoint) -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        pdf.frame = view.bounds
        pdf.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pdf.autoScales = true
        pdf.pageShadowsEnabled = false
        view.addSubview(pdf)
        filter.frame = view.bounds
        filter.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        filter.isUserInteractionEnabled = false
        filter.isHidden = true
        view.addSubview(filter)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        pdf.addGestureRecognizer(tap)
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard view.bounds.width > 0 else { return }
        whenLaidOut?()
        whenLaidOut = nil
        pdf.minScaleFactor = pdf.scaleFactorForSizeToFit * 0.5
        pdf.maxScaleFactor = pdf.scaleFactorForSizeToFit * 6
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: pdf)
        // A link in the page takes the tap for itself.
        if let page = pdf.page(for: p, nearest: false), let a = page.annotation(at: pdf.convert(p, to: page)), a.type == "Link" { return }
        onTap?(p)
    }
    func tint(_ t: Tint, background: ReaderTheme.Paper) {
        filter.isHidden = t == .none
        filter.layer.compositingFilter = t == .night ? "differenceBlendMode" : t == .sepia ? "multiplyBlendMode" : nil
        filter.backgroundColor = t == .sepia ? UIColor(rgb: background.background) : .white
        pdf.pageBreakMargins = UIEdgeInsets(top: 4, left: 0, bottom: 4, right: 0)
        // Under the night filter everything is turned around, the margins too.
        pdf.backgroundColor = t == .none ? UIColor(rgb: background.isDark ? background.background : 0xF2F1EE) : .white
        view.backgroundColor = pdf.backgroundColor
    }
}
