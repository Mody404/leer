import UIKit

/// Moves from one page to the next. The new page is put in place at once, under a picture of the old one, and only the picture
/// is animated: nothing has to wait for the movement to end, and the next tap can cut it short.
@MainActor
final class PageTurner {
    private weak var page: UIView?
    private weak var stage: UIView?
    private var old: UIView?

    init(page: UIView, stage: UIView) { self.page = page; self.stage = stage; stage.clipsToBounds = true }

    static func style(_ chosen: PageTurn) -> PageTurn { Appearance.shared.stillness ? .none : chosen == .slide && UIAccessibility.isReduceMotionEnabled ? .fade : chosen }

    /// Keeps the old page in sight. To be called right before changing it.
    func hold(_ style: PageTurn) {
        settle()
        guard style != .none, let page, let stage, page.window != nil, page.bounds.width > 0, let shot = page.snapshotView(afterScreenUpdates: false) else { return }
        shot.frame = page.frame
        shot.isUserInteractionEnabled = false
        stage.insertSubview(shot, aboveSubview: page)
        old = shot
    }
    /// The new page is there.
    func release(toRight: Bool, _ style: PageTurn) {
        guard let shot = old, let page else { return }
        let done: (Bool) -> Void = { [weak self] _ in
            shot.removeFromSuperview()
            if self?.old === shot { self?.old = nil }
        }
        if style == .slide {
            let way: CGFloat = toRight ? page.bounds.width : -page.bounds.width
            page.transform = CGAffineTransform(translationX: way, y: 0)
            UIView.animate(withDuration: 0.24, delay: 0, options: [.curveEaseOut, .allowUserInteraction], animations: {
                page.transform = .identity
                shot.transform = CGAffineTransform(translationX: -way, y: 0)
            }, completion: done)
        } else {
            UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseInOut, .allowUserInteraction], animations: { shot.alpha = 0 }, completion: done)
        }
    }
    func settle() {
        old?.removeFromSuperview()
        old = nil
        page?.layer.removeAllAnimations()
        page?.transform = .identity
    }
}
