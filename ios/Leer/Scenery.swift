import LeerCore
import SwiftUI

/// Simple landscapes drawn over a colour, always in white and faint, so that what is written on top can be read.
enum Landscape: CaseIterable { case waves, hills, windows, moon, leaves, books, plain }

struct Scenery: View {
    let kind: Landscape
    var body: some View {
        Canvas { g, size in
            let w = Double(size.width), h = Double(size.height), short = min(w, h)
            func wave(_ y: Double, _ height: Double, _ phase: Double) -> Path {
                var p = Path(); p.move(to: CGPoint(x: 0, y: h))
                for i in 0...24 {
                    let x: Double = Double(i) / 24, up: Double = sin((x * 1.6 + phase) * Double.pi)
                    p.addLine(to: CGPoint(x: x * w, y: h * (y + height * up)))
                }
                p.addLine(to: CGPoint(x: w, y: h)); p.closeSubpath(); return p
            }
            func shape(_ points: [(Double, Double)]) -> Path {
                var p = Path(); p.addLines(points.map { CGPoint(x: $0.0 * w, y: $0.1 * h) }); p.closeSubpath(); return p
            }
            let faint = GraphicsContext.Shading.color(.white.opacity(0.13))
            switch kind {
            case .waves:
                g.fill(wave(0.55, 0.07, 0), with: faint); g.fill(wave(0.7, 0.06, 0.6), with: faint); g.fill(wave(0.85, 0.05, 1.2), with: faint)
            case .hills:
                g.fill(shape([(0, 1), (0, 0.8), (0.35, 0.42), (0.6, 0.72), (0.75, 0.58), (1, 0.85), (1, 1)]), with: faint)
                g.fill(shape([(0.3, 1), (0.72, 0.62), (1, 0.78), (1, 1)]), with: faint)
            case .windows:
                let side: Double = short * 0.13, step: Double = side * 1.6
                for c in 0..<3 { for r in 0..<3 {
                    let lit = (c + r * 2) % 4 == 0
                    let x: Double = w - step * Double(3 - c) - side * 0.4, y: Double = h - step * Double(3 - r) - side * 0.2
                    g.fill(Path(CGRect(x: x, y: y, width: side, height: side * 1.15)), with: .color(lit ? Color(rgb: 0xF0DCA6).opacity(0.75) : .white.opacity(0.12)))
                } }
            case .moon:
                let r: Double = short * 0.2
                g.fill(Path(ellipseIn: CGRect(x: w * 0.72, y: h * 0.3, width: r * 2, height: r * 2)), with: .color(Color(rgb: 0xF0DCA6).opacity(0.7)))
                g.fill(wave(0.86, 0.04, 0.3), with: faint)
            case .leaves:
                for i in 0..<5 {
                    let x: Double = w * (0.5 + Double(i) * 0.11), tall: Double = h * (0.35 + Double((i * 3) % 4) * 0.09), bend: Double = w * 0.09
                    var p = Path(); p.move(to: CGPoint(x: x, y: h))
                    p.addQuadCurve(to: CGPoint(x: x + 4, y: h - tall), control: CGPoint(x: x - bend, y: h - tall * 0.55))
                    p.addQuadCurve(to: CGPoint(x: x, y: h), control: CGPoint(x: x + bend, y: h - tall * 0.45)); g.fill(p, with: faint)
                }
            case .books:
                // A few on a shelf, the last one leaning on the rest.
                let unit: Double = short * 0.09
                var x: Double = w - unit * 9.4
                for (wide, tall) in [(1.2, 5.2), (0.9, 4.3), (1.5, 6.0), (1.0, 4.8), (1.3, 5.5)] as [(Double, Double)] {
                    g.fill(Path(CGRect(x: x, y: h - tall * unit, width: wide * unit, height: tall * unit)), with: faint)
                    x += (wide + 0.18) * unit
                }
                var last = Path(); last.addLines([CGPoint(x: x + unit * 0.7, y: h), CGPoint(x: x + unit * 1.7, y: h), CGPoint(x: x + unit * 0.9, y: h - unit * 4.7), CGPoint(x: x - unit * 0.1, y: h - unit * 4.5)]); last.closeSubpath()
                g.fill(last, with: faint)
            case .plain: break
            }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

extension Genre {
    /// Dark enough for white letters.
    var tone: Int {
        switch self {
        case .negra: return 0x3A3D45
        case .suspense: return 0x4B5F73
        case .fantasia: return 0x54465C
        case .cienciaFiccion: return 0x3B4F66
        case .terror: return 0x33303B
        case .romantica: return 0x7D4F5B
        case .historica: return 0x665640
        case .narrativa: return 0x5F6B52
        case .clasicos: return 0x6B5C4A
        case .aventuras: return 0x3F5C50
        case .juvenil: return 0x4F6A72
        case .infantil: return 0x7A5A3E
        case .humor: return 0x80603A
        case .poesia: return 0x6B5C70
        case .comic: return 0x7E4A42
        case .biografia: return 0x74463F
        case .historia: return 0x5E5140
        case .ciencia: return 0x3F5F63
        case .ensayo: return 0x55604B
        case .crecimiento: return 0x4C6A50
        case .viajes: return 0x3D5750
        case .cocina: return 0x7A4F38
        }
    }
    var scene: Landscape {
        switch self {
        case .negra, .comic: return .windows
        case .suspense, .aventuras, .juvenil, .romantica: return .waves
        case .fantasia, .historica, .viajes, .clasicos, .historia: return .hills
        case .cienciaFiccion, .terror, .infantil: return .moon
        case .crecimiento, .poesia, .cocina, .ciencia: return .leaves
        case .narrativa, .ensayo, .biografia, .humor: return .books
        }
    }
}

/// A block of colour with a landscape behind what it holds.
struct Painted<Content: View>: View {
    let tone: Color
    var scene = Landscape.plain
    @ViewBuilder var content: () -> Content
    var body: some View {
        content().foregroundStyle(.white)
            .background { ZStack { tone; Scenery(kind: scene) } }
            .clipShape(RoundedRectangle(cornerRadius: Appearance.shared.corners.block, style: .continuous))
    }
}

/// Gives way a little under the finger.
struct Pressed: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !still ? 0.96 : 1).opacity(configuration.isPressed ? 0.88 : 1)
            .animation(still ? nil : Motion.touch, value: configuration.isPressed)
    }
}

/// Three books that open like a hand of cards.
struct Fan: View {
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var still
    private static let books: [(Int, Landscape, Double)] = [(0x4B5F73, .waves, -13), (0x3F5C50, .hills, 13), (0x7E4A42, .windows, 0)]
    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                let b = Self.books[i]
                ZStack { Color(rgb: b.0); Scenery(kind: b.1) }
                    .frame(width: 96, height: 144).clipShape(RoundedRectangle(cornerRadius: Appearance.shared.corners.cover(96)))
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 5)
                    .rotationEffect(.degrees(open ? b.2 : 0), anchor: .bottom)
                    .offset(x: open ? b.2 * 3.4 : 0)
            }
        }
        .frame(maxWidth: .infinity).frame(height: 172).accessibilityHidden(true)
        .onAppear { if still { open = true } else { withAnimation(.spring(response: 0.7, dampingFraction: 0.72).delay(0.15)) { open = true } } }
    }
}
