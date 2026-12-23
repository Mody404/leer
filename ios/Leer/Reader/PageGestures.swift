import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Two gestures that can be turned on: a finger along the left edge for the brightness, and a swipe down for a bookmark.
/// Both stay out of the way of choosing text, which begins with the finger still, and of turning pages, which goes sideways.
@MainActor
final class PageGestures: NSObject, UIGestureRecognizerDelegate {
    /// How far the finger has gone since last time, as a part of the height of the page: up is positive.
    var onLight: ((Double) -> Void)?
    var onMark: (() -> Void)?
    var lightAllowed: () -> Bool = { false }
    var markAllowed: () -> Bool = { false }

    private weak var page: UIView?
    private let light = UIPanGestureRecognizer()
    private let mark = UISwipeGestureRecognizer()
    private var touched: TimeInterval = 0
    private static let edge: CGFloat = 32

    init(page: UIView) {
        self.page = page
        super.init()
        light.addTarget(self, action: #selector(lit(_:)))
        light.maximumNumberOfTouches = 1
        light.delegate = self
        mark.addTarget(self, action: #selector(marked(_:)))
        mark.direction = .down
        mark.delegate = self
        page.addGestureRecognizer(light)
        page.addGestureRecognizer(mark)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        touched = ProcessInfo.processInfo.systemUptime
        return g === light ? lightAllowed() && touch.location(in: page).x < Self.edge : markAllowed()
    }
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let page, ProcessInfo.processInfo.systemUptime - touched < 0.4 else { return false }
        if g === light {
            let v: CGPoint = light.velocity(in: page)
            return lightAllowed() && abs(v.y) > abs(v.x) * 1.5
        }
        let p: CGPoint = mark.location(in: page)
        // From the very top it is the notifications that come down.
        return markAllowed() && p.y > 70 && !(lightAllowed() && p.x < Self.edge)
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { g === mark }

    @objc private func lit(_ g: UIPanGestureRecognizer) {
        guard let page, page.bounds.height > 0, g.state == .changed else { return }
        let gone: CGFloat = g.translation(in: page).y
        g.setTranslation(.zero, in: page)
        onLight?(Double(-gone / page.bounds.height))
    }
    @objc private func marked(_ g: UISwipeGestureRecognizer) { onMark?() }
}

/// Keeps the screen upright or on its side while a book is open. The iPad decides for itself when it shares the screen, so it is not offered there.
@MainActor
enum ScreenLock {
    private(set) static var mask: UIInterfaceOrientationMask?

    static func hold(_ way: ReaderSettings.Way) {
        let new: UIInterfaceOrientationMask? = UIDevice.current.userInterfaceIdiom == .pad || way == .free ? nil : way == .upright ? .portrait : .landscape
        guard new != mask else { return }
        mask = new
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                var c = window.rootViewController
                while let now = c { now.setNeedsUpdateOfSupportedInterfaceOrientations(); c = now.presentedViewController }
            }
            if let new { scene.requestGeometryUpdate(.iOS(interfaceOrientations: new)) { _ in } }
        }
    }
}
extension AppDelegate {
    @objc func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        ScreenLock.mask ?? (UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown)
    }
}

/// Notes when each finger is lifted, and takes nothing from anyone.
final class LiftWatch: UIGestureRecognizer {
    var onLift: ((TimeInterval, CGPoint) -> Void)?
    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false; delaysTouchesBegan = false; delaysTouchesEnded = false
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        for t in touches { onLift?(t.timestamp, t.location(in: view)) }
        state = .failed
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
}
