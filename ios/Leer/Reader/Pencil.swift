import LeerCore
import PDFKit
import PencilKit
import SwiftUI
import UIKit
import WebKit

/// Follows the Apple Pencil over the page, apart from the fingers, which keep doing what they did.
@MainActor
final class PencilWatch: NSObject, UIGestureRecognizerDelegate {
    struct Sample { var at: CGPoint; var time: TimeInterval }
    /// All of the drag, in points of the view, when it ends.
    var onEnd: (([Sample]) -> Void)?
    var allowed: () -> Bool = { false }
    private let pan = UIPanGestureRecognizer()
    private var samples: [Sample] = []
    private weak var page: UIView?

    init(page: UIView) {
        self.page = page
        super.init()
        // The simulator has no pencil: its tests ask for the finger to stand in for it.
        if !UserDefaults.standard.bool(forKey: "lapiz-dedo") { pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)] }
        pan.maximumNumberOfTouches = 1
        pan.addTarget(self, action: #selector(moved(_:)))
        pan.delegate = self
        page.addGestureRecognizer(pan)
    }
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { allowed() }
    /// With the pencil down, the page neither turns nor scrolls. Taps go on as usual.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { allowed() && (other is UIPanGestureRecognizer || other is UISwipeGestureRecognizer) }

    @objc private func moved(_ g: UIPanGestureRecognizer) {
        guard let page else { return }
        let p: CGPoint = g.location(in: page), now = ProcessInfo.processInfo.systemUptime
        switch g.state {
        case .began:
            // It is only noticed once it has moved a little: that beginning counts too.
            let gone: CGPoint = g.translation(in: page)
            samples = [Sample(at: CGPoint(x: p.x - gone.x, y: p.y - gone.y), time: now - 0.05), Sample(at: p, time: now)]
        case .changed: samples.append(Sample(at: p, time: now))
        case .ended: let all = samples; samples = []; onEnd?(all)
        default: samples = []
        }
    }
}

// MARK: Over the text of an epub

@MainActor
enum PencilText {
    /// Selects from one point to another, by whole words. The points are of the page of the book, not of the screen.
    private static let select = """
    (function(x1,y1,x2,y2){x1-=window.scrollX;x2-=window.scrollX;y1-=window.scrollY;y2-=window.scrollY;
    var a=document.caretRangeFromPoint(x1,y1),b=document.caretRangeFromPoint(x2,y2);if(!a||!b)return false;
    if(a.compareBoundaryPoints(Range.START_TO_START,b)>0){var t=a;a=b;b=t}
    var r=document.createRange(),w=/[\\p{L}\\p{N}'’-]/u,n=a.startContainer,i=a.startOffset;
    if(n.nodeType===3)while(i>0&&w.test(n.data[i-1]))i--;r.setStart(n,i);
    n=b.startContainer;i=b.startOffset;if(n.nodeType===3)while(i<n.length&&w.test(n.data[i]))i++;r.setEnd(n,i);
    if(r.collapsed||!r.toString().trim())return false;
    var s=window.getSelection();s.removeAllRanges();s.addRange(r);return true})
    """
    /// The page under a point, which may be one of several laid side by side.
    private static func web(at p: CGPoint, in view: UIView) -> WKWebView? {
        var v = view.hitTest(p, with: nil)
        while let now = v { if let w = now as? WKWebView { return w }; v = now.superview }
        return nil
    }
    static func select(from a: CGPoint, to b: CGPoint, in view: UIView) async -> Bool {
        guard let w = web(at: a, in: view) else { return false }
        let from: CGPoint = view.convert(a, to: w.scrollView), to: CGPoint = view.convert(b, to: w.scrollView)
        let zoom: CGFloat = max(0.1, w.scrollView.zoomScale)
        let call = select + "(\(Double(from.x / zoom)),\(Double(from.y / zoom)),\(Double(to.x / zoom)),\(Double(to.y / zoom)))"
        return await withCheckedContinuation { c in w.evaluateJavaScript(call) { value, _ in c.resume(returning: value as? Bool ?? false) } }
    }
}

// MARK: Writing on a PDF

/// What is written by hand on each page of a book. It is kept apart: the file is never changed.
/// Writing it down is done out of the way, in order: with a page full of strokes it would hold up the pencil.
@MainActor
final class InkDrawer {
    private let folder: URL
    private let line = DispatchQueue(label: "tinta", qos: .userInitiated)
    /// On its way to the disk, and which time it was.
    private var going: [Int: (drawing: PKDrawing, time: Int)] = [:]
    private var times = 0
    init(folder: URL) { self.folder = folder }
    private func file(_ page: Int) -> URL { folder.appendingPathComponent("\(page).tinta") }
    func load(_ page: Int) -> PKDrawing? {
        if let g = going[page] { return g.drawing }
        return (try? Data(contentsOf: file(page))).flatMap { try? PKDrawing(data: $0) }
    }
    func save(_ d: PKDrawing, page: Int, failed: @escaping @MainActor () -> Void) {
        times += 1
        let mine = times, file = file(page), folder = folder
        going[page] = (d, mine)
        line.async {
            var good = true
            if d.strokes.isEmpty { try? FileManager.default.removeItem(at: file) } else {
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try d.dataRepresentation().write(to: file, options: .atomic)
                } catch { good = false }
            }
            let done = good
            Task { @MainActor in
                // What could not be written stays at hand while the book is open.
                if !done { failed() } else if self.going[page]?.time == mine { self.going[page] = nil }
            }
        }
    }
    /// Waits for what is on its way: the app may be put to sleep, or the book closed.
    func flush() { line.sync {} }
    /// The pages that have something written.
    var pages: Set<Int> { Set(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).compactMap { $0.hasSuffix(".tinta") ? Int($0.dropLast(6)) : nil }) }
}

extension Sheet {
    init(_ p: PDFPage, full: CGRect?) { let now = p.bounds(for: .cropBox); self.init(full: full ?? now, shown: now, turned: p.rotation) }
}
extension Sheet.Fit { var transform: CGAffineTransform { CGAffineTransform(a: CGFloat(scale), b: 0, c: 0, d: CGFloat(scale), tx: CGFloat(x), ty: CGFloat(y)) } }

/// What is written, drawn as part of the page when it is only being read.
final class PdfWriting: PDFAnnotation {
    private let picture: CGImage, size: CGSize, turned: CGFloat

    init?(_ d: PKDrawing, sheet: Sheet, full: CGRect, turned degrees: Int, night: Bool) {
        let all = CGRect(origin: .zero, size: sheet.size), r = d.bounds.insetBy(dx: -4, dy: -4).intersection(all)
        guard !r.isNull, r.width > 0, r.height > 0 else { return nil }
        var made: UIImage?
        // At night black ink comes out white, as it does while writing.
        UITraitCollection(userInterfaceStyle: night ? .dark : .light).performAsCurrent { made = d.image(from: r, scale: 2.5) }
        guard let made, let cg = (night ? Self.turnedAround(made) : made).cgImage else { return nil }
        picture = cg; size = r.size; turned = CGFloat(degrees) * .pi / 180
        // From the page as seen, with the axis going down, to the page as the file has it.
        let place = CGAffineTransform(translationX: full.midX, y: full.midY).rotated(by: turned)
        let seen = CGRect(x: r.minX - all.width / 2, y: all.height / 2 - r.maxY, width: r.width, height: r.height)
        super.init(bounds: seen.applying(place), forType: .stamp, withProperties: nil)
    }
    required init?(coder: NSCoder) { return nil }

    /// The night filter turns the colours of the whole page around, and with this they come out as they were.
    private static func turnedAround(_ i: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = i.scale; format.opaque = false
        let r = CGRect(origin: .zero, size: i.size)
        return UIGraphicsImageRenderer(size: i.size, format: format).image { c in
            UIColor.white.setFill(); c.fill(r)
            i.draw(in: r, blendMode: .difference, alpha: 1)
            i.draw(in: r, blendMode: .destinationIn, alpha: 1)
        }
    }
    override func draw(with box: PDFDisplayBox, in c: CGContext) {
        c.saveGState()
        c.translateBy(x: bounds.midX, y: bounds.midY)
        c.rotate(by: turned)
        c.draw(picture, in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        c.restoreGState()
    }
}

/// The sheet of glass over the page that takes the writing, and the tools.
@MainActor
final class InkGlass: NSObject, PKCanvasViewDelegate {
    let canvas = PKCanvasView()
    private let tools = PKToolPicker()
    var onChange: (() -> Void)?
    private var loading = false
    /// Nothing the canvas says before it is written on is news: it may be about what was there before.
    var used = false

    override init() {
        super.init()
        canvas.backgroundColor = .clear; canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.delegate = self
        canvas.accessibilityIdentifier = "lienzo"
        // On an iPhone there is only the finger. On an iPad it goes by what is chosen in its settings.
        if UIDevice.current.userInterfaceIdiom == .phone || UserDefaults.standard.bool(forKey: "lapiz-dedo") { canvas.drawingPolicy = .anyInput }
        tools.addObserver(canvas)
    }
    func show(_ on: Bool, night: Bool) {
        canvas.overrideUserInterfaceStyle = night ? .dark : .light
        tools.colorUserInterfaceStyle = night ? .dark : .light
        tools.setVisible(on, forFirstResponder: canvas)
        if on { canvas.becomeFirstResponder() } else { canvas.resignFirstResponder() }
    }
    func put(_ d: PKDrawing) { loading = true; canvas.drawing = d; loading = false }
    func canvasViewDidBeginUsingTool(_ v: PKCanvasView) { used = true }
    func canvasViewDrawingDidChange(_ v: PKCanvasView) { if !loading, used { onChange?() } }

    /// The stroke that began to write, made before the canvas was there.
    static func stroke(_ samples: [PencilWatch.Sample]) -> PKStroke? {
        guard let start = samples.first?.time else { return nil }
        let way: [Trace.Point] = Trace.filled(samples.map { Trace.Point(x: Double($0.at.x), y: Double($0.at.y), time: $0.time - start) }, gap: 4)
        guard !way.isEmpty else { return nil }
        let points: [PKStrokePoint] = way.map { p in
            PKStrokePoint(location: CGPoint(x: p.x, y: p.y), timeOffset: p.time, size: CGSize(width: 2.6, height: 2.6), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))
    }
}

/// Above the page while writing.
struct WritingBar: View {
    @ObservedObject var model: PdfModel
    /// The page changes here.
    @ObservedObject var spot: Spot
    var body: some View {
        HStack(spacing: 0) {
            Button { model.stopWriting() } label: { Text(tr("Listo")).font(.subheadline.weight(.semibold)).padding(.horizontal, 12).frame(minHeight: 48).contentShape(Rectangle()) }
            Spacer(minLength: 0)
            // On an iPad the tools have their own.
            if UIDevice.current.userInterfaceIdiom == .phone {
                icon("arrow.uturn.backward", tr("Deshacer")) { model.undoWriting() }
                icon("arrow.uturn.forward", tr("Rehacer")) { model.redoWriting() }
            }
            // Each on the side where that page lies.
            if model.readsLeftward { ahead("chevron.left"); behind("chevron.right") } else { behind("chevron.left"); ahead("chevron.right") }
        }
        .buttonStyle(Springy()).foregroundStyle(Color.primary).padding(.horizontal, 4).background(.bar).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
    private func behind(_ name: String) -> some View { icon(name, tr("Página anterior")) { model.write(ahead: false) }.disabled(model.page <= 1) }
    private func ahead(_ name: String) -> some View { icon(name, tr("Página siguiente")) { model.write(ahead: true) }.disabled(model.page >= model.pageCount) }
    private func icon(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 18)).frame(width: 46, height: 48).contentShape(Rectangle()) }.accessibilityLabel(label)
    }
}
