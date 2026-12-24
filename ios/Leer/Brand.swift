import SwiftUI

/// A shape written in the measures of the logo, 232 wide and 364 tall.
private struct Drawn: Shape {
    let draw: (inout Path) -> Void
    func path(in r: CGRect) -> Path {
        var p = Path(); draw(&p)
        return p.applying(CGAffineTransform(translationX: r.minX, y: r.minY).scaledBy(x: r.width / 232, y: r.height / 364))
    }
    static let cover = Drawn { p in
        p.move(to: CGPoint(x: 22, y: 54)); p.addLine(to: CGPoint(x: 172, y: 54)); p.addQuadCurve(to: CGPoint(x: 190, y: 72), control: CGPoint(x: 190, y: 54))
        p.addLine(to: CGPoint(x: 190, y: 282)); p.addQuadCurve(to: CGPoint(x: 172, y: 300), control: CGPoint(x: 190, y: 300)); p.addLine(to: CGPoint(x: 22, y: 300))
        p.addQuadCurve(to: CGPoint(x: 0, y: 278), control: CGPoint(x: 0, y: 300)); p.addLine(to: CGPoint(x: 0, y: 76)); p.addQuadCurve(to: CGPoint(x: 22, y: 54), control: CGPoint(x: 0, y: 54)); p.closeSubpath()
    }
    static let pages = Drawn { p in
        p.move(to: CGPoint(x: 190, y: 252)); p.addLine(to: CGPoint(x: 28, y: 252)); p.addQuadCurve(to: CGPoint(x: 16, y: 264), control: CGPoint(x: 16, y: 252))
        p.addQuadCurve(to: CGPoint(x: 28, y: 276), control: CGPoint(x: 16, y: 276)); p.addLine(to: CGPoint(x: 190, y: 276)); p.closeSubpath()
    }
    static let tail = Drawn { p in
        p.move(to: CGPoint(x: 112, y: 262)); p.addLine(to: CGPoint(x: 112, y: 318)); p.addCurve(to: CGPoint(x: 172, y: 326), control1: CGPoint(x: 112, y: 356), control2: CGPoint(x: 160, y: 352))
        p.addCurve(to: CGPoint(x: 226, y: 336), control1: CGPoint(x: 184, y: 300), control2: CGPoint(x: 212, y: 314))
    }
}
/// The logo without its name: a book with ears, and a tail that marks the page. The numbers say how much of each has come out.
struct Logo: View {
    var height: CGFloat = 113
    var book = Color(rgb: 0x2446D8), ears = Color(rgb: 0xFF8FB8), pages = Color.white
    var left: CGFloat = 1, right: CGFloat = 1, eyes: CGFloat = 1, tail: CGFloat = 1
    private var k: CGFloat { height / 364 }
    var body: some View {
        ZStack {
            ear(46, left); ear(144, right)
            Drawn.cover.fill(book); Drawn.pages.fill(pages)
            Drawn.tail.trim(from: 0, to: tail).stroke(ears, style: StrokeStyle(lineWidth: 16 * k))
            eye(66); eye(124)
        }
        .frame(width: 232 * k, height: height).accessibilityHidden(true)
    }
    private func ear(_ x: CGFloat, _ out: CGFloat) -> some View { Circle().fill(ears).frame(width: 84 * k, height: 84 * k).position(x: x * k, y: (42 + 74 * (1 - out)) * k) }
    private func eye(_ x: CGFloat) -> some View { Circle().fill(ears).frame(width: 20 * k, height: 20 * k).scaleEffect(x: 1, y: max(0.001, eyes)).position(x: x * k, y: 142 * k) }
}

/// What is seen on opening the app: the ears come out from behind the book, the eyes open, the tail marks the page and the name appears.
/// The app gets ready underneath meanwhile, and a touch goes straight to it.
struct Intro: View {
    let calm: Bool
    let done: () -> Void
    @State private var left: CGFloat = 0
    @State private var right: CGFloat = 0
    @State private var eyes: CGFloat = 0
    @State private var tail: CGFloat = 0
    @State private var named = false
    @State private var leaving = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    /// For the tests: what is seen for a moment cannot be photographed.
    private static var wait: Double { UserDefaults.standard.double(forKey: "intro-espera") }
    static var wanted: Bool { !UserDefaults.standard.bool(forKey: "sin-intro") }

    var body: some View {
        let dark = scheme == .dark, quiet = calm || still, k: CGFloat = 0.31, there = named || quiet
        ZStack {
            Color("Fondo")
            // In the measures of the whole logo: 968 by 364, with the name from 279 on.
            ZStack(alignment: .topLeading) {
                Image("Nombre").resizable().scaledToFit().frame(width: 683 * k).foregroundStyle(Color(rgb: dark ? 0xFFF1F4 : 0x1B1A4B))
                    .offset(x: (there ? 279 : 210) * k, y: 100 * k).opacity(there ? 1 : 0)
                Logo(height: 364 * k, book: Color(rgb: dark ? 0x6F8AFF : 0x2446D8), left: quiet ? 1 : left, right: quiet ? 1 : right, eyes: quiet ? 1 : eyes, tail: quiet ? 1 : tail)
                    .offset(x: there ? 0 : 389 * k)
            }
            .frame(width: 968 * k, height: 364 * k, alignment: .topLeading)
            .scaleEffect(leaving && !quiet ? 1.06 : 1)
        }
        .ignoresSafeArea()
        .opacity(leaving ? 0 : 1)
        .contentShape(Rectangle()).onTapGesture { leave() }
        .accessibilityHidden(true)
        .task {
            func rest(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
            if quiet { await rest(0.6 + Self.wait) } else {
                await rest(0.12)
                let pop = Animation.spring(response: 0.38, dampingFraction: 0.58)
                withAnimation(pop) { left = 1 }
                withAnimation(pop.delay(0.09)) { right = 1 }
                await rest(0.34)
                withAnimation(.easeOut(duration: 0.14)) { eyes = 1 }
                withAnimation(.easeInOut(duration: 0.42)) { tail = 1 }
                await rest(0.3)
                withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { named = true }
                await rest(0.55)
                withAnimation(.easeIn(duration: 0.07)) { eyes = 0.1 }
                await rest(0.09)
                withAnimation(.easeOut(duration: 0.1)) { eyes = 1 }
                await rest(0.35 + Self.wait)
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
