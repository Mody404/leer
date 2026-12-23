#if canImport(CoreGraphics)
import CoreGraphics
#endif
import XCTest
@testable import LeerCore

final class SheetTests: XCTestCase {
    func testAPlainPageOnlyGrows() {
        let s = Sheet(full: CGRect(x: 0, y: 0, width: 600, height: 800), shown: CGRect(x: 0, y: 0, width: 600, height: 800), turned: 0)
        XCTAssertEqual(s.size, CGSize(width: 600, height: 800))
        XCTAssertEqual(s.onto(width: 300), Sheet.Fit(scale: 0.5, x: 0, y: 0))
    }
    /// What was written stays on its words when the white margins are cut.
    func testATrimmedPageKeepsTheInkOnItsWords() {
        let s = Sheet(full: CGRect(x: 10, y: 20, width: 600, height: 800), shown: CGRect(x: 60, y: 120, width: 500, height: 600), turned: 0)
        let f = s.onto(width: 1000)
        XCTAssertEqual(f.scale, 2)
        // The left was cut by 50 and the top by 100: 820 - 720.
        XCTAssertEqual(f.x, -100); XCTAssertEqual(f.y, -200)
        XCTAssertEqual(f.back.scale, 0.5); XCTAssertEqual(f.back.x, 50); XCTAssertEqual(f.back.y, 100)
    }
    func testAPageOnItsSideIsMeasuredAsSeen() {
        let r = CGRect(x: 0, y: 0, width: 600, height: 800)
        XCTAssertEqual(Sheet(full: r, shown: r, turned: 90).size, CGSize(width: 800, height: 600))
        XCTAssertEqual(Sheet(full: r, shown: r, turned: -90).size, CGSize(width: 800, height: 600))
        XCTAssertEqual(Sheet(full: r, shown: r, turned: 270).onto(width: 400).scale, 0.5)
        XCTAssertEqual(Sheet(full: r, shown: r, turned: 180).size, CGSize(width: 600, height: 800))
    }
    func testAPageWithoutSizeDoesNotDivideByZero() {
        XCTAssertEqual(Sheet(full: .zero, shown: .zero, turned: 0).onto(width: 100), Sheet.Fit(scale: 1, x: 0, y: 0))
    }
}
