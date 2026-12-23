import LeerCore
import SwiftUI

/// The language of the app: that of the device, or the one chosen here or in the Settings of the device, which keep it in the same place.
@MainActor final class Tongue: ObservableObject {
    static let shared = Tongue()
    private static let key = "AppleLanguages"
    /// Changes when the language does, to draw everything again.
    @Published private(set) var code = "es"
    /// nil when it follows the device.
    var chosen: String? {
        get { (UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[Self.key] as? [String]).map(Language.best) }
        set {
            if let c = newValue { UserDefaults.standard.set([c], forKey: Self.key) } else { UserDefaults.standard.removeObject(forKey: Self.key) }
            start()
        }
    }
    func start() {
        let c = Language.best(UserDefaults.standard.stringArray(forKey: Self.key) ?? Locale.preferredLanguages)
        guard c != "es" else { Language.set("es", words: [:]); code = c; return }
        guard let u = Bundle.main.url(forResource: c, withExtension: "json"), let d = try? Data(contentsOf: u), let w = try? JSONDecoder().decode([String: String].self, from: d) else { return }
        Language.set(c, words: w); code = c
    }
    /// Each language in its own words.
    static func name(_ code: String) -> String { let l = Locale(identifier: code); return (l.localizedString(forLanguageCode: code) ?? code).capitalized(with: l) }
}

struct TongueView: View {
    @ObservedObject private var tongue = Tongue.shared
    var body: some View {
        PageList {
            Section {
                row(tr("El del dispositivo"), nil)
                ForEach(Language.known, id: \.self) { c in row(Tongue.name(c), c) }
            } footer: { Text(tr("Cambia los textos de la app. Los libros siguen en su idioma.")) }
        }
        .settles(on: tongue.code)
        .navigationTitle(tr("Idioma de la app"))
    }
    private func row(_ name: String, _ code: String?) -> some View {
        let on = tongue.chosen == code
        return Button { tongue.chosen = code } label: {
            HStack { Text(name).foregroundStyle(Color.ink); Spacer(); if on { Image(systemName: "checkmark").foregroundStyle(Color.leaf) } }.contentShape(Rectangle())
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
