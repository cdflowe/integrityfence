import SwiftUI
import UIKit

@Observable
class ThemeManager {
    static let shared = ThemeManager()

    var accentColor: Color {
        didSet { saveColor() }
    }

    var customLogoData: Data? {
        didSet { UserDefaults.standard.set(customLogoData, forKey: "customLogoData") }
    }

    var customLogo: UIImage? {
        guard let data = customLogoData else { return nil }
        return UIImage(data: data)
    }

    private let defaultColor = Color(red: 0.93, green: 0.55, blue: 0.14)

    init() {
        if let data = UserDefaults.standard.data(forKey: "accentColorData"),
           let uiColor = try? NSKeyedUnarchiver.unarchivedObject(ofClass: UIColor.self, from: data) {
            accentColor = Color(uiColor)
        } else {
            accentColor = Color(red: 0.93, green: 0.55, blue: 0.14)
        }
        customLogoData = UserDefaults.standard.data(forKey: "customLogoData")
    }

    private func saveColor() {
        let uiColor = UIColor(accentColor)
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: uiColor, requiringSecureCoding: false) {
            UserDefaults.standard.set(data, forKey: "accentColorData")
        }
    }

    func resetColor() {
        accentColor = defaultColor
        UserDefaults.standard.removeObject(forKey: "accentColorData")
    }

    func resetLogo() {
        customLogoData = nil
        UserDefaults.standard.removeObject(forKey: "customLogoData")
    }
}

// Keep backward compatibility — all existing `Theme.orange` references still work
enum Theme {
    static var orange: Color { ThemeManager.shared.accentColor }
    static var darkOrange: Color { ThemeManager.shared.accentColor.opacity(0.85) }
    static let background = Color(.systemGroupedBackground)
    static let cardBackground = Color(.secondarySystemGroupedBackground)
}

// MARK: - Keyboard Dismiss Button

/// The keyboard dismiss icon content for use inside any ToolbarItemGroup(placement: .keyboard)
struct KeyboardDismissIcon: View {
    var body: some View {
        Button {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        } label: {
            Image(systemName: "keyboard.chevron.compact.down")
                .font(.title3)
                .foregroundStyle(Theme.orange)
        }
    }
}

/// Reusable keyboard dismiss toolbar modifier — shows a keyboard-down icon in the accent color
struct KeyboardDismissToolbar: ViewModifier {
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                KeyboardDismissIcon()
            }
        }
    }
}

extension View {
    func keyboardDismissButton() -> some View {
        modifier(KeyboardDismissToolbar())
    }
}
