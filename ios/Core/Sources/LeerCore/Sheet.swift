#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// The page of a PDF as something to write on. What is written is kept by the whole page, measured as it is seen and from its top left corner,
/// so that it stays in place at any size and with the white margins cut or not.
public struct Sheet: Equatable, Sendable {
    /// First the size and then the shift, in points of the canvas.
    public struct Fit: Equatable, Sendable {
        public var scale: Double, x: Double, y: Double
        /// From the canvas to the page.
        public var back: Fit { Fit(scale: 1 / scale, x: -x / scale, y: -y / scale) }
        public init(scale: Double, x: Double, y: Double) { self.scale = scale; self.x = x; self.y = y }
    }
    /// The page as it came, and the part that is seen of it. As the PDF measures them, with the vertical axis going up.
    let full: CGRect, shown: CGRect
    let turned: Int
    public init(full: CGRect, shown: CGRect, turned: Int) { self.full = full; self.shown = shown; self.turned = turned }

    private var onItsSide: Bool { turned % 180 != 0 }
    public var size: CGSize { onItsSide ? CGSize(width: full.height, height: full.width) : full.size }
    /// From the page to a canvas of that width over the part that is seen.
    public func onto(width: Double) -> Fit {
        let seen = Double(onItsSide ? shown.height : shown.width)
        guard seen > 0, width > 0 else { return Fit(scale: 1, x: 0, y: 0) }
        let k = width / seen
        // Only upright pages are trimmed.
        guard !onItsSide else { return Fit(scale: k, x: 0, y: 0) }
        return Fit(scale: k, x: -Double(shown.minX - full.minX) * k, y: -Double(full.maxY - shown.maxY) * k)
    }
}
