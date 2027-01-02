//
//  ThemeColor.swift
//  Yomibulle
//
//  Couleur du thème au choix : boutons, pastilles de chapitres, onglet ouvert. Mêmes couleurs que couleur.dart, sur le PC.
//

import SwiftUI
import UIKit

enum ThemeColor {
    static let key = "Yomibulle.couleur"
    static let start = "rose"

    struct Choice: Identifiable {
        let id: String
        let title: String
        let color: UIColor
    }

    /// Le rose de départ reste celui d'iOS.
    static let palette: [Choice] = [
        .init(id: start, title: "Rose", color: .systemPink),
        .init(id: "rouge", title: "Rouge", color: hex(0xD92D20)),
        .init(id: "orange", title: "Orange", color: hex(0xF07818)),
        .init(id: "ambre", title: "Ambre", color: hex(0xD09000)),
        .init(id: "vert", title: "Vert", color: hex(0x2FA84F)),
        .init(id: "turquoise", title: "Turquoise", color: hex(0x12A5A0)),
        .init(id: "bleu", title: "Bleu", color: hex(0x2F7FF0)),
        .init(id: "indigo", title: "Indigo", color: hex(0x6C69EC)),
        .init(id: "violet", title: "Violet", color: hex(0xA855E0)),
        .init(id: "gris", title: "Gris", color: hex(0x8E8E93))
    ]

    /// Gardée en mémoire : la couleur est demandée à chaque dessin.
    private static var chosen = color(UserDefaults.standard.string(forKey: key) ?? start)

    /// Se recalcule toute seule quand la couleur choisie change.
    static let current = UIColor { traits in chosen.resolvedColor(with: traits) }

    private static func hex(_ value: Int) -> UIColor {
        UIColor(
            red: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1
        )
    }

    static func color(_ choice: String) -> UIColor {
        if let known = palette.first(where: { $0.id == choice }) { return known.color }
        guard choice.count == 7, choice.hasPrefix("#"), let value = Int(choice.dropFirst(), radix: 16) else { return .systemPink }
        return readable(hex(value))
    }

    static func text(_ color: UIColor) -> String {
        let (red, green, blue) = components(color)
        func part(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", part(red), part(green), part(blue))
    }

    private static func components(_ color: UIColor) -> (CGFloat, CGFloat, CGFloat) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: nil)
        return (red, green, blue)
    }

    private static func luminance(_ color: UIColor) -> CGFloat {
        func linear(_ value: CGFloat) -> CGFloat { value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        let (red, green, blue) = components(color)
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// Le blanc des boutons doit se lire dessus, et la couleur se voir sur fond noir.
    static func readable(_ color: UIColor) -> UIColor {
        func mixed(_ color: UIColor, with target: CGFloat) -> UIColor {
            let (red, green, blue) = components(color)
            func part(_ value: CGFloat) -> CGFloat { value + (target - value) * 0.05 }
            return UIColor(red: part(red), green: part(green), blue: part(blue), alpha: 1)
        }
        var color = color
        for _ in 0..<80 where luminance(color) > 0.40 { color = mixed(color, with: 0) }
        for _ in 0..<80 where luminance(color) < 0.08 { color = mixed(color, with: 1) }
        return color
    }

    @MainActor static func choose(_ choice: String) {
        UserDefaults.standard.set(choice, forKey: key)
        chosen = color(choice)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            // une valeur nouvelle suffit pour qu'iOS redessine tout ce qui porte la couleur
            scene.traitOverrides[ThemeColorTrait.self] = choice
            for window in scene.windows { window.tintColor = current }
        }
    }
}

private struct ThemeColorTrait: UITraitDefinition {
    static let defaultValue = ""
    static let affectsColorAppearance = true
}

extension Color {
    /// Remplace celle de SwiftUI dans toute l'app, sans toucher aux écrans d'Aidoku.
    static var accentColor: Color { Color(uiColor: ThemeColor.current) }
}

struct ThemeColorSettingsView: View {
    /// Tenu ici : avec un point dans le nom du réglage, AppStorage ne voit pas toujours qu'il a changé.
    @State private var choice = UserDefaults.standard.string(forKey: ThemeColor.key) ?? ThemeColor.start

    private var isOwn: Bool { !ThemeColor.palette.contains { $0.id == choice } }

    private var own: Binding<Color> {
        Binding {
            Color(uiColor: ThemeColor.color(choice))
        } set: {
            choose(ThemeColor.text(ThemeColor.readable(UIColor($0))))
        }
    }

    private func choose(_ id: String) {
        choice = id
        ThemeColor.choose(id)
    }

    var body: some View {
        List {
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 12)], spacing: 14) {
                    ForEach(ThemeColor.palette) { item in
                        Button { choose(item.id) } label: { dot(item) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.title)
                            .accessibilityAddTraits(item.id == choice ? .isSelected : [])
                    }
                }
                .padding(.vertical, 8)
                ColorPicker(selection: own, supportsOpacity: false) {
                    HStack {
                        Text("Autre couleur")
                        if isOwn { Image(systemName: "checkmark").fontWeight(.semibold) }
                    }
                }
            } footer: {
                Text("Boutons, nombre de chapitres à lire et onglet ouvert prennent cette couleur. Une couleur trop claire ou trop sombre est un peu ajustée pour rester lisible.")
            }
        }
        .navigationTitle("Couleur du thème")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func dot(_ item: ThemeColor.Choice) -> some View {
        Circle()
            .fill(Color(uiColor: item.color))
            .frame(width: 38, height: 38)
            .overlay {
                if item.id == choice { Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(.white) }
            }
            .padding(4)
            .overlay { Circle().strokeBorder(item.id == choice ? Color.primary : .clear, lineWidth: 2.5) }
            .contentShape(Circle())
    }
}
