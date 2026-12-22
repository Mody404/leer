import Foundation

/// What a saved `location` turns out to be. Each reader writes its own kind; every one is understood here as far as possible.
public enum Place: Equatable, Sendable {
    /// Written by this app, for an epub: a Readium locator.
    case locator(String)
    /// Written by the Android app: which chapter, counting from 0. The exact spot is found by progress or by its text.
    case chapter(Int)
    /// A PDF page, counting from 1. The same in every app.
    case page(Int)
    case unknown

    public init(_ location: String) {
        if location.hasPrefix("{") { self = .locator(location); return }
        if let n = Int(location), n > 0 { self = .page(n); return }
        // epubcfi(/6/14!/4/2/1:0): the second number is twice the chapter's place in the book.
        if location.hasPrefix("epubcfi(/6/"), let n = Int(location.dropFirst(11).prefix { $0.isNumber }), n >= 2, n % 2 == 0 {
            self = .chapter(n / 2 - 1); return
        }
        self = .unknown
    }
}

public enum Note {
    /// The words of a footnote's HTML, without the mark that leads back to the text.
    public static func text(_ html: String) -> String {
        var s = html
        for tag in ["script", "style"] { s = s.replacingOccurrences(of: "<\(tag)[^>]*>[\\s\\S]*?</\(tag)>", with: "", options: [.regularExpression, .caseInsensitive]) }
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)</(p|div|li|h[1-6]|blockquote)>|<br[^>]*>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (e, c) in [("&nbsp;", " "), ("&#160;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&amp;", "&")] { s = s.replacingOccurrences(of: e, with: c) }
        return s.split(separator: "\n").map {
            $0.split(whereSeparator: \.isWhitespace).joined(separator: " ").replacingOccurrences(of: "\\s*[↩↑⤴]\u{FE0E}?$", with: "", options: .regularExpression)
        }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

/// Two taps in a row bring up the bars wherever they land. The first may already have turned the page, so it is undone:
/// turning never waits to see whether a second tap comes.
public struct Taps {
    public enum Zone: Equatable, Sendable { case left, middle, right }
    public enum Action: Equatable, Sendable { case showBars, hideBars, turnLeft, turnRight, undoAndShowBars }
    static let gap = 0.32
    private var last: (at: Double, x: Double, y: Double, turned: Bool)?
    public init() {}

    public static func zone(x: Double, width: Double) -> Zone { x < width * 0.3 ? .left : x > width * 0.7 ? .right : .middle }

    public mutating func tap(at t: Double, x: Double, y: Double, width: Double, barsShown: Bool, turnsPages: Bool, oneHand: Bool = false) -> Action {
        if let l = last, t - l.at < Self.gap, abs(l.x - x) < 40, abs(l.y - y) < 40 {
            last = nil
            return l.turned ? .undoAndShowBars : .showBars
        }
        let zone = Self.zone(x: x, width: width)
        let action: Action = barsShown ? .hideBars : !turnsPages || zone == .middle ? .showBars : zone == .left && !oneHand ? .turnLeft : .turnRight
        last = (t, x, y, action == .turnLeft || action == .turnRight)
        return action
    }
}
