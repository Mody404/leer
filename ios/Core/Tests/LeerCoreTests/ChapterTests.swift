import XCTest
@testable import LeerCore

final class ChapterTests: XCTestCase {
    /// A whole book in one file, as many are, with its contents pointing inside it.
    private func book(chapters: Int, words: Int) -> String {
        let text = String(repeating: "La luz del faro cruzaba la bahía. ", count: words / 7)
        return "<html><head><title>x</title></head><body>" + (0..<chapters).map { "<h2 class='t' id=\"c\($0)\">Capítulo \($0)</h2><p>\(text)</p>" }.joined() + "</body></html>"
    }

    func testManyAnchorsAtOnce() {
        let html = "<html><head><meta name=\"a\"/></head><body><p>1234</p><a name='uno'></a><p data-id=\"no\" id = 'dos'>56</p><h1 ID=\"tres\">78</h1><p id=\"dos\">90</p></body></html>"
        let o = ChapterList.offsets(of: ["uno", "dos", "tres", "a", "no", "nada"], in: html)
        XCTAssertEqual(o["uno"], 0.4); XCTAssertEqual(o["dos"], 0.4); XCTAssertEqual(o["tres"], 0.6); XCTAssertEqual(o["a"], 0)
        XCTAssertNil(o["no"]); XCTAssertNil(o["nada"])
        XCTAssertEqual(ChapterList.offset(of: "tres", in: html), 0.6)
    }
    func testAnchorsOfABigFileAreQuick() {
        let html = book(chapters: 200, words: 1400), ids = (0..<200).map { "c\($0)" }
        let start = Date()
        let all = ChapterList.offsets(of: Set(ids), in: html)
        print("MEDIDA anclas:", html.utf8.count, "bytes", Date().timeIntervalSince(start))
        XCTAssertEqual(all.count, 200)
        XCTAssertEqual(all["c100"]!, 0.5, accuracy: 0.01)
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }
    func testFindingTheChapterByHalves() {
        for n in [0, 1, 2, 7, 64] {
            let l = ChapterList((0..<n).map { ("\($0)", 0.1 + Double($0) / 100) })
            for k in 0...120 {
                let p = Double(k) / 120
                XCTAssertEqual(l.index(at: p), l.items.lastIndex { $0.start <= p + 0.00001 })
                XCTAssertEqual(l.next(after: p), l.items.first { $0.start > p + 0.00001 })
            }
        }
    }
}
