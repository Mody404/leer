import LeerCore
import SwiftUI
import UIKit

extension HighlightColor {
    /// Its name, in the language of the app.
    var spoken: String {
        switch self { case .amarillo: return tr("amarillo"); case .verde: return tr("verde"); case .azul: return tr("azul"); case .rosa: return tr("rosa") }
    }
}
extension HighlightColor { var rgb: Int { [.amarillo: 0xE0B23C, .verde: 0x7FA867, .azul: 0x6C9BD1, .rosa: 0xDA7F9B][self]! } }

extension HighlightStyle {
    var name: String {
        switch self {
        case .relleno: return tr("Relleno")
        case .marcador: return tr("Rotulador")
        case .subrayado: return tr("Línea")
        case .doble: return tr("Doble línea")
        case .punteado: return tr("Punteado")
        case .ondas: return tr("Ondas")
        case .rayas: return tr("Rayas")
        case .lunares: return tr("Lunares")
        case .cuadros: return tr("Cuadros")
        case .recuadro: return tr("Recuadro")
        case .tachado: return tr("Tachado")
        }
    }

    /// How it is drawn over a line of the page. It goes on top of the words, so it never covers them.
    func css(_ rgb: Int) -> String {
        func c(_ alpha: Double) -> String { "rgba(\(rgb >> 16 & 255),\(rgb >> 8 & 255),\(rgb & 255),\(alpha))" }
        func image(_ i: String, _ size: String = "") -> String { "background-image:\(i) !important;" + (size.isEmpty ? "" : "background-size:\(size) !important;") }
        switch self {
        case .relleno: return "background-color:\(c(0.35)) !important;border-radius:3px;"
        case .marcador: return image("linear-gradient(to bottom,transparent 42%,\(c(0.5)) 42%,\(c(0.5)) 94%,transparent 94%)")
        case .subrayado: return "border-bottom:2.5px solid \(c(1));"
        case .doble: return "border-bottom:5px double \(c(1));"
        case .punteado: return "border-bottom:3px dotted \(c(1));"
        case .ondas:
            let wave = "%3Csvg xmlns='http://www.w3.org/2000/svg' width='10' height='5'%3E%3Cpath d='M0 3.6Q2.5 -0.4 5 2.5T10 1.4' fill='none' stroke='%23\(String(format: "%06x", rgb))' stroke-width='1.8'/%3E%3C/svg%3E"
            return "background:url(&quot;data:image/svg+xml,\(wave)&quot;) left bottom/10px 5px repeat-x !important;"
        case .rayas: return image("repeating-linear-gradient(-45deg,\(c(0.32)) 0 3px,transparent 3px 7px)")
        case .lunares: return "background-color:\(c(0.13)) !important;" + image("radial-gradient(circle,\(c(0.45)) 1.5px,transparent 1.9px)", "7px 7px")
        case .cuadros: return image("linear-gradient(\(c(0.33)) 1px,transparent 1px),linear-gradient(90deg,\(c(0.33)) 1px,transparent 1px)", "6px 6px") + "border-radius:2px;"
        case .recuadro: return "border:1.8px solid \(c(0.95));border-radius:5px;"
        case .tachado: return image("linear-gradient(to bottom,transparent 48%,\(c(0.95)) 48%,\(c(0.95)) 56%,transparent 56%)")
        }
    }

    /// The same, drawn by the app: for samples and lists.
    func draw(_ g: inout GraphicsContext, _ r: CGRect, _ color: Color) {
        func line(_ y: CGFloat, _ w: CGFloat, dash: [CGFloat] = []) {
            g.stroke(Path { $0.move(to: CGPoint(x: r.minX, y: y)); $0.addLine(to: CGPoint(x: r.maxX, y: y)) }, with: .color(color), style: StrokeStyle(lineWidth: w, lineCap: dash.isEmpty ? .butt : .round, dash: dash))
        }
        switch self {
        case .relleno: g.fill(Path(roundedRect: r, cornerRadius: 3), with: .color(color.opacity(0.35)))
        case .marcador: g.fill(Path(CGRect(x: r.minX, y: r.minY + r.height * 0.42, width: r.width, height: r.height * 0.52)), with: .color(color.opacity(0.5)))
        case .subrayado: line(r.maxY - 1.5, 2.5)
        case .doble: line(r.maxY - 4.5, 1.5); line(r.maxY - 1, 1.5)
        case .punteado: line(r.maxY - 1.5, 2.6, dash: [0.1, 5])
        case .ondas:
            g.stroke(Path { p in
                p.move(to: CGPoint(x: r.minX, y: r.maxY - 2.5))
                var x = r.minX, up = true
                while x < r.maxX { p.addQuadCurve(to: CGPoint(x: x + 5, y: r.maxY - 2.5), control: CGPoint(x: x + 2.5, y: r.maxY + (up ? -6 : 1))); x += 5; up.toggle() }
            }, with: .color(color), lineWidth: 1.6)
        case .rayas:
            var inside = g
            inside.clip(to: Path(r))
            var x = r.minX - r.height
            while x < r.maxX { inside.stroke(Path { $0.move(to: CGPoint(x: x, y: r.maxY)); $0.addLine(to: CGPoint(x: x + r.height, y: r.minY)) }, with: .color(color.opacity(0.45)), lineWidth: 3); x += 9.5 }
        case .lunares:
            g.fill(Path(r), with: .color(color.opacity(0.13)))
            for x in stride(from: r.minX + 3.5, to: r.maxX, by: 7) { for y in stride(from: r.minY + 3.5, to: r.maxY, by: 7) { g.fill(Path(ellipseIn: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)), with: .color(color.opacity(0.75))) } }
        case .cuadros:
            g.stroke(Path { p in
                for x in stride(from: r.minX, through: r.maxX, by: 6) { p.move(to: CGPoint(x: x, y: r.minY)); p.addLine(to: CGPoint(x: x, y: r.maxY)) }
                for y in stride(from: r.minY, through: r.maxY, by: 6) { p.move(to: CGPoint(x: r.minX, y: y)); p.addLine(to: CGPoint(x: r.maxX, y: y)) }
            }, with: .color(color.opacity(0.33)), lineWidth: 1)
        case .recuadro: g.stroke(Path(roundedRect: r.insetBy(dx: 1, dy: 1), cornerRadius: 5), with: .color(color), lineWidth: 1.8)
        case .tachado: line(r.midY + 1, 1.8)
        }
    }
}

/// A sample of a style.
struct StyleSample: View {
    let style: HighlightStyle, color: HighlightColor
    var body: some View {
        Text("Aa Bb").font(.system(.callout, design: .serif)).padding(.horizontal, 3)
            .background { Canvas { g, size in var c = g; style.draw(&c, CGRect(origin: .zero, size: size), Color(rgb: color.rgb)) }.padding(-1) }
            .accessibilityHidden(true)
    }
}
/// Highlighted text outside the book, in a list: the style shows in a strip at the side.
struct Highlighted: View {
    let text: String, color: HighlightColor, style: HighlightStyle
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Canvas { g, size in var c = g; style.draw(&c, CGRect(origin: .zero, size: size), Color(rgb: color.rgb)) }.frame(width: 22, height: 20).accessibilityHidden(true)
            Text(text)
        }
    }
}

/// A sentence as a picture to share.
struct QuoteCard: View {
    let text: String, title: String, author: String, skin: Skin, dark: Bool
    private func c(_ p: Skin.Part) -> Color { Color(rgb: (dark ? skin.dark : skin.light)[p.rawValue]) }
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("«\(text)»").font(.system(size: text.count > 280 ? 24 : text.count > 120 ? 30 : 38, design: .serif)).lineSpacing(7).foregroundStyle(c(.ink))
            HStack(spacing: 14) {
                Capsule().fill(c(.leaf)).frame(width: 5, height: 44)
                VStack(alignment: .leading, spacing: 3) { Text(title).font(.system(size: 19, weight: .semibold)).foregroundStyle(c(.ink)); Text(author).font(.system(size: 17)).foregroundStyle(c(.quiet)) }
            }
        }
        .padding(48).frame(width: 600, alignment: .leading).background(c(.page))
    }
    @MainActor static func picture(text: String, book: Book, dark: Bool) -> Image? {
        let r = ImageRenderer(content: QuoteCard(text: String(text.prefix(700)), title: book.title, author: book.authors.joined(separator: ", "), skin: Appearance.shared.skin, dark: dark))
        r.scale = 2
        return r.uiImage.map { Image(uiImage: $0) }
    }
}
