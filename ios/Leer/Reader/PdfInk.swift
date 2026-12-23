import LeerCore
import PDFKit
import UIKit

/// One line of a highlight on the page of a PDF. It is only drawn: the file is never changed.
final class PdfInk: PDFAnnotation {
    let markId: String
    /// How much text the whole highlight takes.
    let length: Int
    private let look: HighlightStyle
    private let rgb: Int

    init(_ mark: Mark, line: CGRect, turnedAround: Bool) {
        markId = mark.id
        length = mark.text?.count ?? 0
        look = mark.style
        let color = (mark.color ?? .amarillo).rgb
        // The night turns the colours of the whole page around, and with this they come out as they were.
        rgb = turnedAround ? 0xFFFFFF - color : color
        super.init(bounds: line.insetBy(dx: -1, dy: -1), forType: .stamp, withProperties: nil)
    }
    required init?(coder: NSCoder) { return nil }

    /// Here the vertical axis goes up: the foot of the line is at `minY`.
    override func draw(with box: PDFDisplayBox, in c: CGContext) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        guard r.width > 0, r.height > 0 else { return }
        let base = UIColor(rgb: rgb), thick: CGFloat = max(0.7, r.height * 0.09)
        func ink(_ alpha: CGFloat) -> CGColor { base.withAlphaComponent(alpha).cgColor }
        func line(_ y: CGFloat, _ width: CGFloat) {
            c.setLineWidth(width)
            c.move(to: CGPoint(x: r.minX, y: y))
            c.addLine(to: CGPoint(x: r.maxX, y: y))
            c.strokePath()
        }
        c.saveGState()
        c.setStrokeColor(ink(1))
        switch look {
        case .relleno: c.setFillColor(ink(0.35)); c.fill(r)
        case .marcador: c.setFillColor(ink(0.5)); c.fill(CGRect(x: r.minX, y: r.minY + r.height * 0.06, width: r.width, height: r.height * 0.52))
        case .subrayado: line(r.minY + thick / 2, thick)
        case .doble: line(r.minY + thick * 0.3, thick * 0.6); line(r.minY + thick * 1.6, thick * 0.6)
        case .punteado:
            c.setLineCap(.round)
            c.setLineDash(phase: 0, lengths: [0.1, thick * 2])
            line(r.minY + thick / 2, thick)
        case .ondas:
            let y: CGFloat = r.minY + thick, step: CGFloat = max(2, r.height * 0.28)
            var x: CGFloat = r.minX, up = true
            c.setLineWidth(thick * 0.75)
            c.move(to: CGPoint(x: x, y: y))
            while x < r.maxX {
                let to: CGFloat = min(r.maxX, x + step)
                c.addQuadCurve(to: CGPoint(x: to, y: y), control: CGPoint(x: (x + to) / 2, y: y + (up ? step * 0.7 : -step * 0.7)))
                x = to
                up.toggle()
            }
            c.strokePath()
        case .rayas:
            c.clip(to: r)
            c.setStrokeColor(ink(0.4))
            c.setLineWidth(thick * 1.4)
            var x: CGFloat = r.minX - r.height
            while x < r.maxX {
                c.move(to: CGPoint(x: x, y: r.minY))
                c.addLine(to: CGPoint(x: x + r.height, y: r.maxY))
                x += thick * 4
            }
            c.strokePath()
        case .lunares:
            c.setFillColor(ink(0.13)); c.fill(r)
            c.setFillColor(ink(0.6))
            let step: CGFloat = max(2.5, r.height * 0.36), dot: CGFloat = step * 0.4
            for x in stride(from: r.minX + step / 2, to: r.maxX, by: step) {
                for y in stride(from: r.minY + step / 2, to: r.maxY, by: step) { c.fillEllipse(in: CGRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot)) }
            }
        case .cuadros:
            c.setStrokeColor(ink(0.4))
            c.setLineWidth(thick * 0.5)
            let step: CGFloat = max(2.5, r.height * 0.33)
            for x in stride(from: r.minX, through: r.maxX, by: step) { c.move(to: CGPoint(x: x, y: r.minY)); c.addLine(to: CGPoint(x: x, y: r.maxY)) }
            for y in stride(from: r.minY, through: r.maxY, by: step) { c.move(to: CGPoint(x: r.minX, y: y)); c.addLine(to: CGPoint(x: r.maxX, y: y)) }
            c.strokePath()
        case .recuadro:
            c.setLineWidth(thick * 0.8)
            c.stroke(r)
        case .tachado: line(r.midY, thick * 0.8)
        }
        c.restoreGState()
    }
}

/// The page of a PDF, with this app's own entries in the menu over selected text. Copying and the dictionary come with the system.
final class PdfPages: PDFView {
    var choices: [(title: String, run: @MainActor () -> Void)] = []

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard !choices.isEmpty, !(currentSelection?.string ?? "").isEmpty else { return }
        let entries: [UIAction] = choices.map { choice in
            let run = choice.run
            return UIAction(title: choice.title) { _ in run() }
        }
        builder.insertChild(UIMenu(title: "", options: .displayInline, children: entries), atStartOfMenu: .standardEdit)
    }
}
