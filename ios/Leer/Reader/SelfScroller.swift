import LeerCore
import UIKit
import WebKit

/// Moves the text up by itself, at a steady speed. A finger on the page takes over while it is there.
@MainActor
final class SelfScroller: NSObject, ObservableObject {
    @Published private(set) var running = false
    /// Points a second.
    var speed = 28.0
    weak var page: UIView?
    /// The end of the chapter: goes on to the next, and says whether there was one.
    var onBottom: (() async -> Bool)?
    /// Now and then, how far into the chapter it is.
    var onWhile: ((Double) -> Void)?

    private var link: CADisplayLink?
    /// More exact than what the screen can show: at low speeds a frame moves less than a dot.
    private var exact: CGFloat?
    /// How far into the chapter it is, from 0 to 1.
    private(set) var part: Double?
    private var waiting = false
    private var told = 0.0
    /// Which of the times it was started this is: what an earlier one left waiting must not turn the page of this one.
    private var turn = 0
    /// Something lies over the page.
    var held: () -> Bool = { false }

    func start() {
        guard !running else { return }
        turn += 1
        running = true; waiting = false; exact = nil; part = nil; told = 0
        let l = CADisplayLink(target: self, selector: #selector(step(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        UIAccessibility.post(notification: .announcement, argument: tr("Avance automático en marcha"))
    }
    func stop() {
        guard running else { return }
        link?.invalidate()
        link = nil
        running = false
    }

    @objc private func step(_ l: CADisplayLink) {
        guard !waiting, !held(), UIApplication.shared.applicationState == .active, let page, let scroll = Self.visible(in: page, middle: CGPoint(x: page.bounds.midX, y: page.bounds.midY), of: page) else { return }
        if scroll.isTracking || scroll.isDecelerating { exact = nil; part = nil; return }
        let seconds = min(0.1, max(0, l.targetTimestamp - l.timestamp))
        let bottom: CGFloat = scroll.contentSize.height - scroll.bounds.height + scroll.contentInset.bottom
        let now: CGFloat = scroll.contentOffset.y
        var y: CGFloat = now
        if let e = exact, abs(e - now) < 2 { y = e }
        if now >= bottom - 0.5 {
            waiting = true; exact = nil; part = nil
            let mine = turn
            Task { [weak self] in
                // Time to read what is left on the screen.
                try? await Task.sleep(for: .seconds(3))
                guard let self, self.running, self.turn == mine else { return }
                // A sheet may have been opened meanwhile: it is asked again once it is gone.
                if self.held() { self.waiting = false; return }
                let more = await self.onBottom?() ?? false
                guard self.turn == mine else { return }
                if !more { self.stop() }
                try? await Task.sleep(for: .seconds(1))
                if self.turn == mine { self.waiting = false }
            }
            return
        }
        y = min(bottom, y + CGFloat(speed * seconds))
        exact = y
        let dots: CGFloat = max(1, page.traitCollection.displayScale)
        scroll.contentOffset = CGPoint(x: scroll.contentOffset.x, y: (y * dots).rounded() / dots)
        told += seconds
        guard scroll.contentSize.height > 0 else { return }
        let gone = min(1, max(0, Double(y / scroll.contentSize.height)))
        part = gone
        if told > 8 { told = 0; onWhile?(gone) }
    }

    /// The chapters lie side by side; this is the one in front.
    private static func visible(in v: UIView, middle: CGPoint, of page: UIView) -> UIScrollView? {
        if let w = v as? WKWebView { return w.convert(w.bounds, to: page).contains(middle) ? w.scrollView : nil }
        for s in v.subviews { if let found = visible(in: s, middle: middle, of: page) { return found } }
        return nil
    }
}
