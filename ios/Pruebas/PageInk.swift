import UIKit
import XCTest

/// Where the lines of text are on the screen, seen in a picture of it: a web page does not say where its lines end.
/// All in points from the top.
struct PageInk {
    struct Line { var top: Double; var bottom: Double }
    let lines: [Line]
    /// From one line to the next, for most of them.
    let step: Double

    /// Lines between `from` and `to`, whatever the colours of the paper and the letters.
    init(_ shot: XCUIScreenshot, from: CGFloat, to: CGFloat, paper given: Int? = nil) {
        let image: UIImage = shot.image
        guard let picture: CGImage = image.cgImage else { lines = []; step = 0; return }
        let width: Int = picture.width, height: Int = picture.height
        let scale: Double = Double(height) / Double(image.size.height)
        var grey = [UInt8](repeating: 0, count: width * height)
        grey.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) -> Void in
            let context: CGContext? = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let first: Int = max(0, Int(Double(from) * scale)), last: Int = min(height, Int(Double(to) * scale))
        guard first < last else { lines = []; step = 0; return }

        var tally = [Int](repeating: 0, count: 256)
        for y in stride(from: first, to: last, by: 3) { for x in stride(from: 0, to: width, by: 3) { tally[Int(grey[y * width + x])] += 1 } }
        let paper: Int = given ?? tally.firstIndex(of: tally.max() ?? 0) ?? 255

        var found: [Line] = []
        for y in first..<last {
            var ink: Int = 0
            for x in 0..<width where abs(Int(grey[y * width + x]) - paper) > 90 { ink += 1 }
            guard ink >= 3 else { continue }
            let at: Double = Double(y) / scale
            // An accent may stand clear of its letter.
            if let end: Double = found.last?.bottom, at - end < 2 { found[found.count - 1].bottom = at + 1 / scale } else { found.append(Line(top: at, bottom: at + 1 / scale)) }
        }
        let kept: [Line] = found.filter { $0.bottom - $0.top >= 3 }
        lines = kept
        let steps: [Double] = zip(kept.dropFirst(), kept).map { $0.bottom - $1.bottom }.sorted()
        step = steps.isEmpty ? 0 : steps[steps.count / 2]
    }
}

extension PageInk {
    /// How far from grey the most coloured part is, 0 to 255. What the system puts at the top and the bottom is left out.
    static func colour(_ shot: XCUIScreenshot) -> Int {
        guard let picture: CGImage = shot.image.cgImage else { return 255 }
        // Small, so that a loose dot at the edge of a letter does not count.
        let width: Int = 60, height: Int = 120
        var dots = [UInt8](repeating: 0, count: width * height * 4)
        dots.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) -> Void in
            let context: CGContext? = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.interpolationQuality = .medium
            context?.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var most: Int = 0
        for i in (8 * width)..<(114 * width) {
            let r = Int(dots[i * 4]), g = Int(dots[i * 4 + 1]), b = Int(dots[i * 4 + 2])
            most = max(most, max(r, g, b) - min(r, g, b))
        }
        return most
    }
}

extension PageInk {
    /// Whether the yellow of the intro fills the screen. What lies over all but is hidden from accessibility can only be told by looking.
    static func intro(_ shot: XCUIScreenshot) -> Bool {
        guard let picture: CGImage = shot.image.cgImage else { return false }
        let side: Int = 20
        var dots = [UInt8](repeating: 0, count: side * side * 4)
        dots.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) -> Void in
            let context: CGContext? = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        var yellow: Int = 0
        for i in 0..<(side * side) where Int(dots[i * 4]) - Int(dots[i * 4 + 2]) > 120 { yellow += 1 }
        return yellow > side * side / 2
    }
}
