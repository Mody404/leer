import SwiftUI

/// The book of the logo, 200 wide and 280 tall. `fold` is how far its flap has come: outside the cover (-1), on edge (0) and folded over it (1).
private struct LogoCover: Shape {
    var fold: CGFloat
    var animatableData: CGFloat { get { fold } set { fold = newValue } }
    func path(in r: CGRect) -> Path {
        let k = r.width / 200, f = min(1, max(0, fold)); func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * k, y: r.minY + y * k) }
        var s = Path()
        s.move(to: p(0, 20)); s.addQuadCurve(to: p(20, 0), control: p(0, 0)); s.addLine(to: p(180, 0)); s.addQuadCurve(to: p(200, 20), control: p(200, 0))
        s.addLine(to: p(200, 30)); s.addLine(to: p(200 - 30 * f, 30 + 16 * f)); s.addLine(to: p(200 - 30 * f, 250 - 16 * f)); s.addLine(to: p(200, 250))
        s.addLine(to: p(200, 260)); s.addQuadCurve(to: p(180, 280), control: p(200, 280)); s.addLine(to: p(20, 280)); s.addQuadCurve(to: p(0, 260), control: p(0, 280)); s.closeSubpath()
        return s
    }
}
private struct LogoFlap: Shape {
    var fold: CGFloat
    var animatableData: CGFloat { get { fold } set { fold = newValue } }
    func path(in r: CGRect) -> Path {
        let k = r.width / 200, f = fold, a = abs(f), x = 200 - 100 * f, top = 26 + 54 * a, foot = 254 - 54 * a; func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * k, y: r.minY + y * k) }
        var s = Path()
        s.move(to: p(200, 26)); s.addLine(to: p(200, 254)); s.addLine(to: p(x + 14.1 * f, foot + 7.6 * a)); s.addQuadCurve(to: p(x, foot - 16 * a), control: p(x, foot))
        s.addLine(to: p(x, top + 16 * a)); s.addQuadCurve(to: p(x + 14.1 * f, top - 7.6 * a), control: p(x, top)); s.closeSubpath()
        return s
    }
}
/// The logo without its name.
struct BookMark: View {
    var height: CGFloat = 105, fold: CGFloat = 1
    var book: Color, flap: Color
    var body: some View {
        ZStack { LogoCover(fold: fold).fill(book); LogoFlap(fold: fold).fill(flap) }.frame(width: height * 200 / 280, height: height).accessibilityHidden(true)
    }
}

/// What is seen on opening the app: the flap folds over the book and the name comes out from behind it. The app gets ready underneath meanwhile, and a touch goes straight to it.
struct Intro: View {
    let calm: Bool
    let done: () -> Void
    @State private var fold: CGFloat = -1
    @State private var named = false
    @State private var leaving = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    private static let name: CGFloat = 176
    /// For the tests: what is seen for a moment cannot be photographed.
    private static var wait: Double { UserDefaults.standard.double(forKey: "intro-espera") }
    static var wanted: Bool { !UserDefaults.standard.bool(forKey: "sin-intro") }

    var body: some View {
        let dark = scheme == .dark, ink = Color(rgb: dark ? 0xECEAE4 : 0x1C1C1A), quiet = calm || still
        ZStack {
            Color("Fondo")
            HStack(spacing: 0) {
                BookMark(height: 92, fold: quiet ? 1 : fold, book: ink, flap: Color(rgb: dark ? 0x5C6955 : 0x9DAC93)).zIndex(1)
                Image("Nombre").resizable().scaledToFit().frame(width: Self.name).foregroundStyle(ink)
                    .offset(x: named || quiet ? 0 : -44).opacity(named || quiet ? 1 : 0)
                    .padding(.leading, 20).frame(width: named || quiet ? Self.name + 20 : 0, alignment: .leading)
            }
            .scaleEffect(leaving && !quiet ? 1.06 : 1)
        }
        .ignoresSafeArea()
        .opacity(leaving ? 0 : 1)
        .contentShape(Rectangle()).onTapGesture { leave() }
        .accessibilityHidden(true)
        .task {
            func rest(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
            if quiet { await rest(0.6 + Self.wait) } else {
                await rest(0.15)
                withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) { fold = 1 }
                await rest(0.4)
                withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { named = true }
                await rest(0.85 + Self.wait)
            }
            leave()
        }
    }
    private func leave() {
        guard !leaving else { return }
        withAnimation(calm ? nil : .easeIn(duration: 0.24)) { leaving = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + (calm ? 0 : 0.25)) { done() }
    }
}
