import LeerCore
import SwiftUI

/// How things move in the whole app: quick, with a little spring, and only in answer to the person.
enum Motion {
    /// For what the finger does.
    static let touch = Animation.spring(response: 0.26, dampingFraction: 0.68)
    /// For what appears, goes or changes place.
    static let place = Animation.spring(response: 0.38, dampingFraction: 0.84)
}

/// A switch that stretches under the finger and settles with a spring. For the person who cannot see it, the system's own.
struct SoftToggle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
            Haptic.tap()
        } label: {
            HStack(spacing: 12) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(Knob(on: configuration.isOn))
        // With the system's own style, or it would be this one again, for ever.
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
    }

    private struct Knob: ButtonStyle {
        let on: Bool
        @Environment(\.accessibilityReduceMotion) private var still
        @Environment(\.isEnabled) private var enabled
        func makeBody(configuration: Configuration) -> some View {
            let held = configuration.isPressed && !still
            return HStack(spacing: 12) {
                configuration.label
                ZStack(alignment: on ? .trailing : .leading) {
                    Capsule().fill(on ? Color.leaf : Color.quiet.opacity(0.32))
                    Capsule().fill(.white).shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                        .overlay { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color(rgb: 0x3A3A38)).scaleEffect(on ? 1 : 0.2).opacity(on ? 1 : 0) }
                        .frame(width: held ? 31 : 25, height: 25).padding(3)
                }
                .frame(width: 52, height: 31)
            }
            .opacity(enabled ? 1 : 0.45)
            .animation(still ? nil : Motion.touch, value: on)
            .animation(still ? nil : Motion.touch, value: held)
        }
    }
}
extension ToggleStyle where Self == SoftToggle { static var soft: SoftToggle { SoftToggle() } }

/// A small jump when a value changes: a thumb up, a bookmark, a star.
private struct Hop<V: Equatable>: ViewModifier {
    let value: V
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content.scaleEffect(up ? 1.28 : 1)
            .onChange(of: value) { _ in
                guard !still else { return }
                withAnimation(.spring(response: 0.16, dampingFraction: 0.6)) { up = true }
                Task { try? await Task.sleep(for: .milliseconds(130)); withAnimation(Motion.touch) { up = false } }
            }
    }
}

/// One icon turning into another, where the system knows how.
private struct Morph: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) { content.contentTransition(.symbolEffect(.replace)) } else { content.contentTransition(.opacity) }
    }
}
/// A number whose figures roll to the next one.
private struct Rolls<V: Equatable>: ViewModifier {
    let value: V
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View { content.contentTransition(still ? .identity : .numericText()).animation(still ? nil : Motion.place, value: value) }
}
/// Changes with a spring when a value does, unless the person prefers things still.
private struct Springs<V: Equatable>: ViewModifier {
    let value: V, animation: Animation
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View { content.animation(still ? nil : animation, value: value) }
}
/// On an iPad a window of the system leaves half of the screen unused: this one takes the height there is.
private struct Roomy: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) { content.presentationSizing(.page) } else { content }
    }
}
/// One beside the other where there is room for both, and one under the other where there is not, or the letters are very large.
struct Beside<Content: View>: View {
    var spacing: CGFloat = 14
    /// All as tall as the tallest. Their blocks have to be `card(tall: true)`.
    var even = false
    @ViewBuilder var content: () -> Content
    @Environment(\.horizontalSizeClass) private var wide
    @Environment(\.dynamicTypeSize) private var letters
    var body: some View {
        let row = wide == .regular && !letters.isAccessibilitySize
        let layout: AnyLayout = row ? AnyLayout(HStackLayout(alignment: .top, spacing: spacing)) : AnyLayout(VStackLayout(spacing: spacing))
        layout { content() }.fixedSize(horizontal: false, vertical: even)
    }
}
extension View {
    func roomy() -> some View { modifier(Roomy()) }
    func rolls<V: Equatable>(on value: V) -> some View { modifier(Rolls(value: value)) }
    func springs<V: Equatable>(on value: V, _ animation: Animation = Motion.place) -> some View { modifier(Springs(value: value, animation: animation)) }
    func hop<V: Equatable>(on value: V) -> some View { modifier(Hop(value: value)) }
    func morphs() -> some View { modifier(Morph()) }
}
