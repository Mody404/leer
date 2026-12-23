import LeerCore
import SwiftUI

/// Where something that was asked for is.
enum Doing: Equatable { case nothing, going, done }

/// The words of a button that become a wait and then a tick, always in the same room.
struct DoingLabel: View {
    let text: String
    let state: Doing
    var tint = Color.ink
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Text(text).opacity(state == .nothing ? 1 : 0)
            .overlay {
                if state == .going { ProgressView().tint(tint).transition(.opacity) }
                if state == .done { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(tint).transition(still ? .opacity : .scale(scale: 0.4).combined(with: .opacity)) }
            }
            .animation(still ? nil : Motion.touch, value: state)
            .accessibilityElement(children: .ignore).accessibilityLabel(text)
    }
}

extension View {
    /// Moves with what changes, unless the person prefers it not to.
    func settles<V: Equatable>(on value: V) -> some View { modifier(Settles(value: value)) }
}
private struct Settles<V: Equatable>: ViewModifier {
    let value: V
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View { content.animation(still ? nil : Motion.place, value: value) }
}

/// Something that went wrong, said inside a form.
struct Wrong: View {
    let text: String
    var body: some View { Label(text, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
}

extension Format {
    /// "hoy", "ayer" or the day.
    static func lately(_ ms: Double) -> String {
        let d = Date(timeIntervalSince1970: ms / 1000)
        if Calendar.current.isDateInToday(d) { return tr("hoy") }
        if Calendar.current.isDateInYesterday(d) { return tr("ayer") }
        return d.formatted(.dateTime.day().month(.abbreviated).year().locale(Language.locale))
    }
}

extension ServerError {
    /// In plain words, for whoever is signing in.
    var text: String {
        switch self {
        case .invalid: return tr("Esa dirección no es válida. Escríbela así: libros.ejemplo.com")
        case .noServer: return tr("No se encuentra nada en esa dirección. Comprueba que esté bien escrita y que el servidor esté encendido.")
        case .offline: return tr("No hay conexión a internet. Compruébala e inténtalo de nuevo.")
        case .unsafe: return tr("La conexión con ese servidor no es segura, y no se ha enviado nada. Avisa a quien lo lleva: puede que su certificado haya caducado.")
        case .notLeer: return tr("En esa dirección hay algo, pero no es un servidor de Leer. Pide la dirección exacta a quien te invitó.")
        }
    }
}

/// Bars for each day, that grow once when they arrive. Touching or going over them says what each was.
struct DayBars: View {
    struct Bar: Equatable, Identifiable { let day: String, value: Double, text: String; var id: String { day } }
    let title: String
    let bars: [Bar]
    let total: String
    @State private var grown = false
    @State private var chosen: String?
    @Environment(\.accessibilityReduceMotion) private var still
    private var top: Double { max(bars.map(\.value).max() ?? 0, 0.0001) }
    private var shown: Bar? { bars.first { $0.id == chosen } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(Color.quiet)
                Text(shown?.text ?? total).font(.title(.title2)).foregroundStyle(Color.ink).contentTransition(.numericText()).monospacedDigit()
                Text(shown.map { Self.name($0.day) } ?? tr("Los últimos 30 días")).font(.caption).foregroundStyle(Color.quiet)
            }
            columns.frame(height: 110)
        }
        .animation(still ? nil : Motion.touch, value: chosen)
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(spoken)
        .onAppear { if still { grown = true } else { withAnimation(.easeOut(duration: 0.45)) { grown = true } } }
    }
    private var columns: some View {
        GeometryReader { g in
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(bars) { b in
                    UnevenTop(radius: 3).fill(b.value > 0 ? Color.leaf : Color.soft).opacity(chosen == nil || chosen == b.id ? 1 : 0.4)
                        .frame(height: max(3, g.size.height * b.value / top))
                        .scaleEffect(y: grown ? 1 : 0.02, anchor: .bottom)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 8).onChanged { pick($0.location.x, g.size.width) }.onEnded { _ in chosen = nil })
            .simultaneousGesture(SpatialTapGesture().onEnded { t in let was = chosen; pick(t.location.x, g.size.width); if was == chosen { chosen = nil } })
        }
    }
    private func pick(_ x: CGFloat, _ width: CGFloat) {
        guard !bars.isEmpty, width > 0 else { return }
        chosen = bars[min(bars.count - 1, max(0, Int(x / width * CGFloat(bars.count))))].id
    }
    private var spoken: String {
        guard let best = bars.max(by: { $0.value < $1.value }), best.value > 0 else { return total }
        return tr("\(total) en los últimos 30 días. El día que más, \(Self.name(best.day)): \(best.text)")
    }
    static func name(_ day: String) -> String {
        let p = day.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 && (1...12).contains(p[1]) ? "\(p[2]) \(Format.months[p[1] - 1])" : day
    }
}
/// Round at the top and flat where it stands.
private struct UnevenTop: Shape {
    let radius: CGFloat
    func path(in r: CGRect) -> Path {
        let k = min(radius, r.width / 2, r.height)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.minY + k))
        p.addQuadCurve(to: CGPoint(x: r.minX + k, y: r.minY), control: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX - k, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + k), control: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
