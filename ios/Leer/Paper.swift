import LeerCore
import SwiftUI
import UIKit

/// The screen like one of electronic ink: greys and no colour, a white that does not glare, and things that change without moving.
enum PaperMode: String, CaseIterable { case off, reading, all
    var name: String { ["off": tr("No"), "reading": tr("Al leer"), "all": tr("En toda la app")][rawValue]! }
}

extension Skin {
    /// All of it in greys. The pane over the window takes the white down from here.
    static let ink = Skin(id: "papel-electronico", title: Phrase("Papel electrónico"), light: [0xF4F4F4, 0xFFFFFF, 0x111111, 0x4A4A4A, 0xE4E4E4, 0x2B2B2B], dark: [0x141414, 0x202020, 0xD8D8D8, 0xA2A2A2, 0x2E2E2E, 0xC8C8C8])
}

/// Lies over everything in its window, also over what opens later: sheets, menus and the open book.
/// It has to be there from the outside: covers, pictures and the pages of a book are drawn each by a different hand.
struct PaperPane: UIViewRepresentable {
    let on: Bool
    /// How white white is.
    let white: Double

    func makeUIView(context: Context) -> Holder { Holder() }
    func updateUIView(_ v: Holder, context: Context) { v.wear(on, white) }
    static func dismantleUIView(_ v: Holder, coordinator: ()) { v.wear(false, 1) }

    final class Holder: UIView {
        private let grey = UIView(), shade = UIView()
        private var on = false, white = 1.0
        /// An open book takes this view out of its window, and the panes have to stay in it.
        private weak var place: UIWindow?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            for (i, v) in [grey, shade].enumerated() {
                v.isUserInteractionEnabled = false; v.accessibilityElementsHidden = true
                v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                v.layer.zPosition = CGFloat(100_000 + i)
            }
            // Of what is under it, only how light it is comes through.
            grey.backgroundColor = UIColor(white: 0.5, alpha: 1); grey.layer.compositingFilter = "saturationBlendMode"
            shade.layer.compositingFilter = "multiplyBlendMode"
        }
        required init?(coder: NSCoder) { return nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, window !== place else { return }
            place = window; lay()
        }
        func wear(_ on: Bool, _ white: Double) {
            guard on != self.on || white != self.white else { return }
            self.on = on; self.white = white; lay()
        }
        private func lay() {
            guard on, let place else { grey.removeFromSuperview(); shade.removeFromSuperview(); return }
            shade.backgroundColor = UIColor(white: CGFloat(white), alpha: 1)
            for v in [grey, shade] where v.superview !== place { v.frame = place.bounds; place.addSubview(v) }
        }
    }
}

/// Without movement: on paper things are there or they are not.
private struct AtOnce: ViewModifier {
    @ObservedObject private var look = Appearance.shared
    func body(content: Content) -> some View {
        let still = look.stillness
        return content.transaction { t in if still { t.animation = nil; t.disablesAnimations = true } }
    }
}
extension View { func onPaper() -> some View { modifier(AtOnce()) } }

/// Turning it on, where and how white.
struct PaperCard: View {
    @ObservedObject private var look = Appearance.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "text.book.closed").foregroundStyle(Color.leaf).accessibilityHidden(true)
                Text(tr("Papel electrónico")).font(.callout.weight(.semibold))
            }
            Picker(tr("Papel electrónico"), selection: $look.paper) { ForEach(PaperMode.allCases, id: \.self) { Text($0.name).tag($0) } }.pickerStyle(.segmented)
            if look.paper != .off {
                HStack(spacing: 12) {
                    Image(systemName: "sun.min").foregroundStyle(Color.quiet).accessibilityHidden(true)
                    Slider(value: $look.white, in: 0.6...1).accessibilityLabel(tr("Blanco del papel"))
                    Image(systemName: "sun.max").foregroundStyle(Color.quiet).accessibilityHidden(true)
                }
            }
            Text(tr("Como un lector de tinta: en blanco y negro, con un blanco suave y sin animaciones, para cansar menos la vista.")).font(.footnote).foregroundStyle(Color.quiet)
        }
    }
}
