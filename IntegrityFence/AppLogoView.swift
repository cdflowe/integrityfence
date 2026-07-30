import SwiftUI

struct AppLogoView: View {
    var height: CGFloat = 100

    var body: some View {
        if let customLogo = ThemeManager.shared.customLogo {
            Image(uiImage: customLogo)
                .resizable()
                .scaledToFit()
                .frame(height: height)
        } else {
            Image("IntegrityLogo")
                .resizable()
                .scaledToFit()
                .frame(height: height)
        }
    }
}
