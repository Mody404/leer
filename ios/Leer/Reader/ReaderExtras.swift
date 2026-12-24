import LeerCore
import SwiftUI
import UIKit

extension View {
    /// Something small that floats over the page.
    func floating(_ corner: CGFloat = 26) -> some View {
        background(.regularMaterial, in: RoundedRectangle(cornerRadius: corner, style: .continuous)).shadow(color: .black.opacity(0.15), radius: 8, y: 3)
    }
}

extension View {
    /// A few words that float over the foot of the page.
    func pilled() -> some View { font(.subheadline.weight(.medium)).padding(.horizontal, 18).padding(.vertical, 3).frame(minHeight: 50).floating().padding(.horizontal, 12) }
}

/// The bars and sheets of the reader are light or dark as the page is, whatever the template of the app: one that is dark by day
/// too has ink that could not be read on them. So words there go in the colours of the system, and this is the accent.
extension Color {
    static var leafOnBar: Color {
        let l = Appearance.shared.leaf
        let day = UIColor(rgb: Tone.readable(l.light, on: 0xF6F6F6)), night = UIColor(rgb: Tone.readable(l.dark, on: 0x1C1C1E))
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? night : day })
    }
}

extension Color {
    /// For what takes something away. The red of the system is too pale for small words.
    static let eraseOnBar = Color(uiColor: UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? 0xFF8A80 : 0xB3261E) })
}

/// A button without a frame, which gives way under the finger and springs back.
struct Springy: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !still ? 0.86 : 1)
            .opacity(!enabled ? 0.3 : configuration.isPressed ? 0.6 : 1)
            .animation(still ? nil : Motion.touch, value: configuration.isPressed)
    }
}

/// The buttons of the bars and of what floats: under the finger, the place each takes shows itself.
struct BarPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let held = configuration.isPressed
        return configuration.label
            .background { Capsule().fill(Color.primary.opacity(held ? 0.1 : 0)).padding(.vertical, 4) }
            .scaleEffect(held && !still ? 0.92 : 1)
            .opacity(enabled ? 1 : 0.28)
            .animation(still ? nil : Motion.touch, value: held)
    }
}
struct BarIcon: View {
    let icon: String, label: String
    var tint = Color.primary
    var size: CGFloat = 18
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: size)).foregroundStyle(tint).morphs().frame(width: 44, height: 48).contentShape(Rectangle()).hoverEffect(.highlight) }
            .animation(still ? nil : Motion.touch, value: icon).accessibilityLabel(label)
    }
}

/// What only an epub has: the voice, the text that moves by itself, and images.
struct EpubExtras: View {
    @ObservedObject var model: EpubModel
    @ObservedObject var scroller: SelfScroller
    @Environment(\.accessibilityReduceMotion) private var still
    private var growing: AnyTransition { still ? .opacity : .scale(scale: 0.92).combined(with: .opacity) }

    var body: some View {
        VStack(spacing: 10) {
            if model.bars, let image = model.offered { over(tr("Ampliar la imagen"), "arrow.up.left.and.arrow.down.right") { model.picture = image }.transition(growing) }
            if model.bars, model.scrolls { over(tr("Avanzar solo"), "arrow.down.to.line") { model.startScrolling() }.transition(growing) }
            if scroller.running, !model.bars { speed.transition(growing) }
            if let voice = model.voice { ListenBar(voice: voice, rate: $model.settings.voiceRate).transition(growing) }
        }
        .animation(still ? .easeOut(duration: 0.2) : Motion.place, value: [model.voice != nil, scroller.running && !model.bars, model.bars && model.offered != nil])
        .fullScreenCover(isPresented: Binding<Bool>(get: { model.picture != nil }, set: { if !$0 { model.picture = nil } })) { if let p = model.picture { PictureView(image: p) } }
    }

    /// Light, as all that floats here: a dark block in the middle of the page would be louder than the book.
    private func over(_ text: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(text, systemImage: icon).pilled().contentShape(Rectangle()) }.buttonStyle(Springy())
    }
    private var speed: some View {
        HStack(spacing: 4) {
            icon("minus", tr("Más despacio")) { model.settings.scrollSpeed = max(8, (model.settings.scrollSpeed / 1.2).rounded()) }
            icon("pause.fill", tr("Parar el avance")) { scroller.stop() }
            icon("plus", tr("Más deprisa")) { model.settings.scrollSpeed = min(120, (model.settings.scrollSpeed * 1.2).rounded(.up)) }
        }
        .buttonStyle(Springy()).padding(.horizontal, 8).floating()
    }
    private func icon(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).frame(width: 48, height: 44).contentShape(Rectangle()) }.accessibilityLabel(label)
    }
}

/// Right after underlining: another colour, another line or a note, without having to touch the text again.
struct QuickBar: View {
    let model: ReadingModel
    let mark: Mark
    @Namespace private var ring
    @Environment(\.accessibilityReduceMotion) private var still
    private static let some: [HighlightStyle] = [.relleno, .marcador, .subrayado, .ondas]
    private var styles: [HighlightStyle] { Self.some.contains(mark.style) ? Self.some : [mark.style] + Self.some.dropLast() }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(HighlightColor.allCases, id: \.self) { c in colour(c) }
                Divider().frame(height: 26).padding(.horizontal, 4)
                Button { model.fresh = nil; model.panel = .note(mark) } label: { Label(tr("Nota"), systemImage: "square.and.pencil").font(.subheadline.weight(.medium)).lineLimit(1).padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle()) }
                Button { model.takeAway(mark) } label: { Image(systemName: "trash").font(.subheadline.weight(.medium)).frame(width: 40, height: 44).contentShape(Rectangle()) }.accessibilityLabel(tr("Quitar"))
            }
            HStack(spacing: 2) { ForEach(styles, id: \.self) { s in style(s) } }
        }
        .buttonStyle(Springy()).dynamicTypeSize(...DynamicTypeSize.xLarge)
        .animation(still ? nil : Motion.touch, value: mark.color).animation(still ? nil : Motion.touch, value: mark.style)
        .padding(.horizontal, 12).padding(.vertical, 6).floating()
    }

    private func colour(_ c: HighlightColor) -> some View {
        let on: Bool = mark.color == c
        return Button {
            var m = mark
            m.color = c
            UserDefaults.standard.set(c.rawValue, forKey: "color")
            change(m)
        } label: {
            Circle().fill(Color(rgb: c.rgb)).frame(width: 28, height: 28)
                .overlay { Ring(on: on, name: "color", space: ring, shape: Circle(), width: 2).padding(-4) }
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(tr("Color \(c.spoken)")).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func style(_ s: HighlightStyle) -> some View {
        let on: Bool = mark.style == s
        return Button {
            var m = mark
            m.style = s
            UserDefaults.standard.set(s.rawValue, forKey: "estilo")
            change(m)
        } label: {
            StyleSample(style: s, color: mark.color ?? .amarillo).padding(.horizontal, 8).frame(minWidth: 62, minHeight: 44)
                .overlay { Ring(on: on, name: "estilo", space: ring, shape: RoundedRectangle(cornerRadius: 10), width: 1.5) }.contentShape(Rectangle())
        }
        .accessibilityLabel(tr("Estilo \(s.name)")).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func change(_ m: Mark) {
        model.put(m)
        model.offerColours(m)
    }
}

/// Goes around what is chosen, and slides from one to the next.
struct Ring<S: InsettableShape>: View {
    let on: Bool, name: String, space: Namespace.ID, shape: S, width: CGFloat
    var body: some View { if on { shape.strokeBorder(Color.primary, lineWidth: width).matchedGeometryEffect(id: name, in: space).accessibilityHidden(true) } }
}

/// A clear band across the page, with the rest a little dimmed. Only its handle can be touched: the page stays free.
struct Ruler: View {
    let height: CGFloat, paper: ReaderTheme.Paper
    /// Changes with every page, and the band goes back up.
    let place: Double
    @State private var y: CGFloat?
    @State private var from: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { g in
            let most: CGFloat = max(0, g.size.height - height - 30)
            let top: CGFloat = min(most, max(0, y ?? 24))
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 0) {
                    veil.frame(height: top)
                    Color.clear.frame(height: height)
                    veil
                }
                .allowsHitTesting(false).accessibilityHidden(true)
                handle(top, most).offset(y: top + height / 2 - 28)
            }
        }
        .onChange(of: place) { _ in if from == nil { withAnimation(still ? nil : .easeOut(duration: 0.2)) { y = nil } } }
    }
    private var veil: some View { Color(rgb: paper.background).opacity(0.62) }

    private func handle(_ top: CGFloat, _ most: CGFloat) -> some View {
        Capsule().fill(Color(rgb: paper.text).opacity(0.35)).frame(width: 5, height: 36)
            .frame(width: 34, height: 56).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { d in
                    if from == nil { from = top }
                    y = min(most, max(0, (from ?? top) + d.translation.height))
                }
                .onEnded { _ in from = nil })
            .accessibilityElement().accessibilityLabel(tr("Regla de lectura")).accessibilityValue(tr("\(Int(top)) puntos desde arriba"))
            .accessibilityAdjustableAction { way in
                let step: CGFloat = way == .increment ? height / 2 : -height / 2
                y = min(most, max(0, top + step))
            }
    }
}

/// On the narrowest phones its buttons come a little closer together, for all of them to fit.
private struct ListenBar: View {
    @ObservedObject var voice: Voice
    @Binding var rate: Double
    @State private var learning = false
    @Environment(\.accessibilityReduceMotion) private var still
    private static let rates: [Double] = [0.75, 1, 1.25, 1.5, 1.75, 2]

    var body: some View {
        HStack(spacing: 0) {
            icon("backward.end.fill", tr("Frase anterior")) { voice.previous() }
            main
            icon("forward.end.fill", tr("Frase siguiente")) { voice.next() }
            Menu { Picker(tr("Velocidad"), selection: $rate) { ForEach(Self.rates, id: \.self) { Text(text($0)).tag($0) } } } label: { Text(text(rate)).font(.subheadline.weight(.semibold)).frame(minWidth: 50, minHeight: 44) }.accessibilityLabel(tr("Velocidad \(text(rate))"))
            timer
            more
            icon("xmark", tr("Dejar de escuchar")) { voice.stop() }
        }
        .buttonStyle(BarPress()).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, 8).frame(height: 58).floating(29)
    }
    /// The one that is looked for without looking.
    private var main: some View {
        Button { voice.toggle() } label: {
            Image(systemName: voice.playing ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .semibold)).morphs()
                .foregroundStyle(Color(uiColor: .systemBackground)).frame(width: 44, height: 44).background(Color.primary, in: Circle())
                .padding(.horizontal, 6).frame(height: 50).contentShape(Rectangle())
        }
        .buttonStyle(Springy()).animation(still ? nil : Motion.touch, value: voice.playing)
        .accessibilityLabel(voice.playing ? tr("Pausar") : tr("Seguir escuchando"))
    }

    private var timer: some View {
        Menu {
            Picker(tr("Temporizador"), selection: $voice.sleep) {
                Text(tr("Sin temporizador")).tag(Voice.Sleep.off)
                ForEach([10, 20, 30, 60], id: \.self) { (n: Int) in Text(tr("\(n) minutos")).tag(Voice.Sleep.minutes(n)) }
                Text(tr("Al acabar el capítulo")).tag(Voice.Sleep.chapter)
            }
        } label: {
            VStack(spacing: 1) {
                Image(systemName: voice.sleep == .off ? "moon" : "moon.fill").font(.system(size: voice.left == nil ? 16 : 13)).foregroundStyle(voice.sleep == .off ? Color.primary : Color.leafOnBar)
                if let n = voice.left { Text(tr("\(n) min")).font(.system(size: 10, weight: .medium)).monospacedDigit().lineLimit(1).fixedSize().rolls(on: n) }
            }
            .frame(minWidth: 32, maxWidth: 42).frame(height: 50).contentShape(Rectangle()).animation(still ? nil : Motion.place, value: voice.left)
        }
        .accessibilityLabel(tr("Temporizador")).accessibilityValue(voice.left.map { $0 == 1 ? tr("Queda 1 minuto") : tr("Quedan \($0) minutos") } ?? (voice.sleep == .chapter ? tr("Al acabar el capítulo") : ""))
    }
    private var more: some View {
        Menu {
            Button { voice.onChapter?(true) } label: { Label(tr("Capítulo siguiente"), systemImage: "forward") }
            Button { voice.onChapter?(false) } label: { Label(tr("Capítulo anterior"), systemImage: "backward") }
            if voice.options.count > 1 {
                Menu {
                    Picker(tr("Voz"), selection: $voice.chosen) {
                        Text(tr("La mejor que tengas")).tag("")
                        ForEach(voice.options) { o in Text(o.name).tag(o.id) }
                    }
                } label: { Label(tr("Voz"), systemImage: "person.wave.2") }
            }
            Button { if voice.playing { voice.toggle() }; learning = true } label: { Label(voice.hasNatural ? tr("Conseguir más voces") : tr("Conseguir una voz mejor"), systemImage: "arrow.down.circle") }
        } label: { Image(systemName: "ellipsis").frame(minWidth: 32, maxWidth: 42).frame(height: 50).contentShape(Rectangle()) }
        .accessibilityLabel(tr("Voz y capítulos"))
        .sheet(isPresented: $learning) { VoicesSheet().tint(Color.primary) }
    }
    private func text(_ r: Double) -> String { r.formatted(.number.precision(.fractionLength(0...2)).locale(Language.locale)) + "×" }
    private func icon(_ name: String, _ label: String, size: CGFloat = 16, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: size)).morphs().frame(minWidth: 32, maxWidth: 42).frame(height: 50).contentShape(Rectangle()) }
            .animation(still ? nil : Motion.touch, value: name).accessibilityLabel(label)
    }
}

/// The good voices come free with the device, but it does not bring them until they are asked for.
private struct VoicesSheet: View {
    @Environment(\.dismiss) private var dismiss
    private static var steps: [String] { [tr("Abre los Ajustes del dispositivo."), tr("Entra en Accesibilidad y busca el apartado de contenido leído en voz alta."), tr("Toca Voces y después el idioma del libro."), tr("Elige una voz y descarga la versión «Premium» o «Mejorada»."), tr("Vuelve al libro y toca otra vez Leer en voz alta.")] }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(tr("Tu dispositivo tiene voces mucho más naturales. Son gratis, pero hay que descargarlas una vez. Ratona usará sola la mejor.")).foregroundStyle(.secondary)
                    ForEach(Array(Self.steps.enumerated()), id: \.offset) { i, t in
                        HStack(alignment: .firstTextBaseline, spacing: 12) { Text("\(i + 1)").font(.headline).foregroundStyle(Color.leafOnBar).frame(width: 20); Text(t) }.accessibilityElement(children: .combine)
                    }
                    Text(tr("Ocupan entre 100 y 500 MB. Mejor con Wi-Fi.")).font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(24)
            }
            .navigationTitle(tr("Una voz mejor")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Listo")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
