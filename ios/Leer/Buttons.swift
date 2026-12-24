import LeerCore
import SwiftUI

// The buttons, labels, rows and menus of the whole app. A few, and always the same ones:
//
//   .main     what the screen is for. One in sight at a time.
//   .second   what else can be done.
//   .quiet    words alone, inside a block or at the end of one.
//   .icon     a drawing alone, in its 44 points. Needs an accessibilityLabel.
//   .erase    what cannot be undone.
//
// With `role: .destructive` they take the colour of what is erased by themselves.

private struct OnSurface: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Whether what is drawn lies on a block, and not on the page: there a button in the colour of the blocks would not be seen.
    var onSurface: Bool { get { self[OnSurface.self] } set { self[OnSurface.self] = newValue } }
}

struct Filled: ButtonStyle {
    enum Kind { case main, second, erase }
    var kind = Kind.main
    init(secondary: Bool = false) { kind = secondary ? .second : .main }
    init(_ kind: Kind) { self.kind = kind }
    @Environment(\.isEnabled) private var enabled
    @Environment(\.onSurface) private var onSurface
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        let held = configuration.isPressed, erases = kind == .erase || configuration.role == .destructive
        return configuration.label
            .font(.callout.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20).padding(.vertical, 8).frame(minHeight: 48)
            .background(ground(erases), in: Corners.pill)
            .foregroundStyle(words(erases))
            .contentShape(Corners.pill)
            .hoverEffect(.lift)
            .scaleEffect(held && !still ? 0.96 : 1)
            .opacity(!enabled && !asleep ? 0.45 : held ? 0.82 : 1)
            .animation(still ? nil : Motion.touch, value: held)
            .animation(still ? nil : .easeOut(duration: 0.2), value: enabled)
    }
    /// The main one, when it cannot be used yet, is not a faded black: it loses its weight, and can still be read.
    private var asleep: Bool { !enabled && kind == .main }
    private func words(_ erases: Bool) -> Color {
        if asleep { return .quiet }
        return erases ? .danger : kind == .main ? .onMain : .ink
    }
    private func ground(_ erases: Bool) -> Color {
        if asleep { return .soft }
        if kind == .main, !erases { return .main }
        return onSurface ? .soft : .surface
    }
}

/// Words alone. Under the finger the place they take shows itself, without moving what is around.
struct Quiet: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(configuration.role == .destructive ? Color.danger : Color.ink)
            .frame(minWidth: 44, minHeight: 44)
            .background { Corners.pill.fill(Color.quiet.opacity(configuration.isPressed ? 0.16 : 0)).padding(.horizontal, -12) }
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.4)
            .animation(still ? nil : Motion.touch, value: configuration.isPressed)
    }
}

/// A drawing alone. `framed` keeps its ground in sight, for when it floats over something else.
struct IconOnly: ButtonStyle {
    var framed = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.onSurface) private var onSurface
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        let held = configuration.isPressed
        return configuration.label
            .labelStyle(.iconOnly)
            .font(.body.weight(.medium))
            .foregroundStyle(configuration.role == .destructive ? Color.danger : Color.ink)
            .frame(minWidth: 44, minHeight: 44)
            .background {
                if framed { Corners.pill.fill(onSurface ? Color.soft : Color.surface) }
                Corners.pill.fill(Color.quiet.opacity(held ? 0.16 : 0))
            }
            .contentShape(Rectangle())
            .hoverEffect(.highlight)
            .scaleEffect(held && !still ? 0.9 : 1)
            .opacity(enabled ? 1 : 0.3)
            .animation(still ? nil : Motion.touch, value: held)
    }
}

/// Gives way a little under the finger. For covers, blocks and whatever is a button without looking like one.
struct Pressed: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !still ? 0.96 : 1).opacity(configuration.isPressed ? 0.88 : 1)
            .animation(still ? nil : Motion.touch, value: configuration.isPressed)
    }
}

/// A whole row that is a button, outside of a list: it is tinted, and stays where it is.
struct RowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
            .background { RoundedRectangle(cornerRadius: min(12, Appearance.shared.corners.block)).fill(Color.quiet.opacity(configuration.isPressed ? 0.12 : 0)).padding(.horizontal, -8) }
            .animation(.easeOut(duration: configuration.isPressed ? 0.05 : 0.25), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == Filled {
    static var main: Filled { Filled(.main) }
    static var second: Filled { Filled(.second) }
    static var erase: Filled { Filled(.erase) }
}
extension ButtonStyle where Self == Quiet { static var quiet: Quiet { Quiet() } }
extension ButtonStyle where Self == IconOnly {
    static var icon: IconOnly { IconOnly() }
    static var framedIcon: IconOnly { IconOnly(framed: true) }
}
extension ButtonStyle where Self == RowPress { static var row: RowPress { RowPress() } }

// MARK: Buttons that wait

/// Where something that was asked for is.
enum Doing: Equatable { case nothing, going, done }

/// The words of a button that become a wait and then a tick, always in the same room.
struct DoingLabel: View {
    let text: String
    let state: Doing
    var tint = Color.ink
    var icon: String?
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Group { if let icon { Label(text, systemImage: icon) } else { Text(text) } }
            .opacity(state == .nothing ? 1 : 0)
            .overlay {
                if state == .going { ProgressView().tint(tint).transition(.opacity) }
                if state == .done { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(tint).transition(still ? .opacity : .scale(scale: 0.4).combined(with: .opacity)) }
            }
            .animation(still ? nil : Motion.touch, value: state)
            .accessibilityElement(children: .ignore).accessibilityLabel(text)
            .accessibilityValue(state == .going ? tr("En curso") : state == .done ? tr("Hecho") : "")
    }
}

/// A button for something that takes a while: it keeps its size and its colour, and a second touch meanwhile does nothing.
struct Act: View {
    let text: String
    var icon: String?
    var kind = Filled.Kind.main
    /// From side to side.
    var wide = false
    let state: Doing
    let action: () -> Void
    private var tint: Color { kind == .main ? .onMain : kind == .erase ? .danger : .ink }
    var body: some View {
        Button { if state == .nothing { action() } } label: {
            DoingLabel(text: text, state: state, tint: tint, icon: icon).frame(maxWidth: wide ? .infinity : nil)
        }
        .buttonStyle(Filled(kind))
    }
}

// MARK: Labels and filters

/// A small button with a word or two: a way in, a choice (`on`), or a filter that can be taken off (`removes`).
struct Chip: View {
    let text: String
    var icon: String?
    var removes = false
    /// Chosen or not, when it is one of several.
    var on: Bool?
    let action: () -> Void
    var body: some View {
        Button(action: action) { ChipLabel(text: text, icon: icon, removes: removes, on: on ?? false) }
            .buttonStyle(Pressed())
            .accessibilityLabel(removes ? tr("Quitar el filtro \(text)") : text)
            .accessibilityAddTraits(on == true ? .isSelected : [])
    }
}
struct ChipLabel: View {
    let text: String
    var icon: String?
    var removes = false
    var on = false
    @Environment(\.onSurface) private var onSurface
    private var full: Bool { removes || on }
    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).imageScale(.small) }
            Text(text).lineLimit(1)
            if removes { Image(systemName: "xmark").imageScale(.small) }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(full ? Color.onMain : Color.ink)
        .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 38)
        .background(full ? Color.main : onSurface ? Color.soft : Color.surface, in: Corners.pill)
        // It looks 38 high and answers to 44.
        .contentShape(Rectangle().inset(by: -3))
        .springs(on: full, Motion.touch)
    }
}

// MARK: Rows

/// What a row says: a drawing, a name, and if need be a line under it and something at the end.
/// In a list the system puts the arrow of a NavigationLink; outside of one, `leads`.
struct Line<End: View>: View {
    let title: String
    var icon: String?
    var text = ""
    var leads = false
    @ViewBuilder var end: () -> End
    var body: some View {
        HStack(spacing: 14) {
            if let icon { Image(systemName: icon).font(.body).foregroundStyle(Color.leaf).frame(width: 28).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.medium)).foregroundStyle(Color.ink)
                if !text.isEmpty { Text(text).font(.footnote).foregroundStyle(Color.quiet) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            end().font(.subheadline).foregroundStyle(Color.quiet)
            if leads { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet).accessibilityHidden(true) }
        }
        .frame(minHeight: 44).contentShape(Rectangle())
    }
}
extension Line where End == EmptyView {
    init(title: String, icon: String? = nil, text: String = "", leads: Bool = false) { self.init(title: title, icon: icon, text: text, leads: leads) { EmptyView() } }
}

/// One of several, with a tick on the one chosen.
struct PickLine: View {
    let title: String
    var icon: String?
    var text = ""
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button { action(); Haptic.tap() } label: {
            Line(title: title, icon: icon, text: text) {
                Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Color.leaf)
                    .scaleEffect(on ? 1 : 0.4).opacity(on ? 1 : 0).springs(on: on, Motion.touch).accessibilityHidden(true)
            }
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: Menus

/// The end of a menu, apart from the rest and in red: what takes something away.
/// The rest goes in `Section`s without a title, two to four entries each: first what is done most, then keeping, then opinion.
struct MenuErase: View {
    let text: String
    var icon = "trash"
    let action: () -> Void
    var body: some View { Section { Button(role: .destructive, action: action) { Label(text, systemImage: icon) } } }
}
