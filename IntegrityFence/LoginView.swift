import SwiftUI

struct LoginView: View {
    @State private var auth = AuthManager.shared
    @State private var enteredPIN = ""
    @State private var showError = false
    @State private var isShaking = false
    @FocusState private var pinFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            // Logo & title
            VStack(spacing: 16) {
                AppLogoView(height: 120)

                Text(CompanyInfo.name)
                    .font(.title)
                    .fontWeight(.bold)
                    .foregroundStyle(Theme.orange)

                Text("Enter your PIN to continue")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer().frame(height: 48)

            // PIN dots
            HStack(spacing: 16) {
                ForEach(0..<4, id: \.self) { index in
                    Circle()
                        .fill(index < enteredPIN.count ? Theme.orange : Color.gray.opacity(0.3))
                        .frame(width: 20, height: 20)
                        .overlay {
                            Circle()
                                .stroke(Theme.orange.opacity(0.3), lineWidth: 1)
                        }
                }
            }
            .offset(x: isShaking ? -10 : 0)
            .animation(
                isShaking ? .default.repeatCount(3, autoreverses: true).speed(6) : .default,
                value: isShaking
            )

            if showError {
                Text("Incorrect PIN")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.top, 12)
            }

            Spacer().frame(height: 48)

            // Number pad
            VStack(spacing: 16) {
                ForEach(0..<3, id: \.self) { row in
                    HStack(spacing: 24) {
                        ForEach(1...3, id: \.self) { col in
                            let number = row * 3 + col
                            PINButton(label: "\(number)") {
                                appendDigit("\(number)")
                            }
                        }
                    }
                }

                HStack(spacing: 24) {
                    // Empty placeholder
                    Color.clear
                        .frame(width: 72, height: 72)

                    PINButton(label: "0") {
                        appendDigit("0")
                    }

                    // Delete button
                    Button {
                        if !enteredPIN.isEmpty {
                            enteredPIN.removeLast()
                            showError = false
                        }
                    } label: {
                        Image(systemName: "delete.backward.fill")
                            .font(.title2)
                            .foregroundStyle(.primary)
                            .frame(width: 72, height: 72)
                    }
                }
            }

            Spacer()
        }
        .padding()
        .background(Theme.background)
    }

    private func appendDigit(_ digit: String) {
        guard enteredPIN.count < 4 else { return }
        enteredPIN += digit
        showError = false

        if enteredPIN.count == 4 {
            attemptLogin()
        }
    }

    private func attemptLogin() {
        if auth.login(pin: enteredPIN) {
            // Success — parent view will react to auth.isLoggedIn
        } else {
            showError = true
            isShaking = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                isShaking = false
                enteredPIN = ""
            }
        }
    }
}

struct PINButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.title)
                .fontWeight(.medium)
                .foregroundStyle(.primary)
                .frame(width: 72, height: 72)
                .background(Theme.cardBackground)
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
        }
    }
}

// MARK: - Admin PIN Setup (First Login)

struct AdminPINSetupView: View {
    @State private var auth = AuthManager.shared
    @State private var step: SetupStep = .enterNew
    @State private var newPIN = ""
    @State private var confirmPIN = ""
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var isShaking = false

    enum SetupStep { case enterNew, confirm }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 16) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.orange)

                Text("Set Admin PIN")
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundStyle(Theme.orange)

                Text(step == .enterNew
                     ? "Choose a 4-digit Admin PIN"
                     : "Confirm your new Admin PIN")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Spacer().frame(height: 48)

            // PIN dots
            HStack(spacing: 16) {
                let currentPIN = step == .enterNew ? newPIN : confirmPIN
                ForEach(0..<4, id: \.self) { index in
                    Circle()
                        .fill(index < currentPIN.count ? Theme.orange : Color.gray.opacity(0.3))
                        .frame(width: 20, height: 20)
                        .overlay {
                            Circle()
                                .stroke(Theme.orange.opacity(0.3), lineWidth: 1)
                        }
                }
            }
            .offset(x: isShaking ? -10 : 0)
            .animation(
                isShaking ? .default.repeatCount(3, autoreverses: true).speed(6) : .default,
                value: isShaking
            )

            if showError {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.top, 12)
            }

            if step == .confirm {
                Button {
                    withAnimation {
                        step = .enterNew
                        newPIN = ""
                        confirmPIN = ""
                        showError = false
                    }
                } label: {
                    Text("Start Over")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
            }

            Spacer().frame(height: 48)

            // Number pad
            VStack(spacing: 16) {
                ForEach(0..<3, id: \.self) { row in
                    HStack(spacing: 24) {
                        ForEach(1...3, id: \.self) { col in
                            let number = row * 3 + col
                            PINButton(label: "\(number)") {
                                appendDigit("\(number)")
                            }
                        }
                    }
                }

                HStack(spacing: 24) {
                    // Enter button (visible on confirm step when 4 digits entered)
                    if step == .confirm && confirmPIN.count == 4 {
                        Button {
                            submitPIN()
                        } label: {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title)
                                .foregroundStyle(.green)
                                .frame(width: 72, height: 72)
                        }
                    } else {
                        Color.clear.frame(width: 72, height: 72)
                    }

                    PINButton(label: "0") {
                        appendDigit("0")
                    }

                    Button {
                        deleteDigit()
                    } label: {
                        Image(systemName: "delete.backward.fill")
                            .font(.title2)
                            .foregroundStyle(.primary)
                            .frame(width: 72, height: 72)
                    }
                }
            }

            Spacer()
        }
        .padding()
        .background(Theme.background)
    }

    private func submitPIN() {
        if confirmPIN == newPIN {
            auth.leadPIN = newPIN
            auth.markAdminPINSet()
        } else {
            errorMessage = "PINs don't match — try again"
            showError = true
            isShaking = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                isShaking = false
                confirmPIN = ""
            }
        }
    }

    private func appendDigit(_ digit: String) {
        showError = false
        if step == .enterNew {
            guard newPIN.count < 4 else { return }
            newPIN += digit
            if newPIN.count == 4 {
                // Don't allow 0000 as final PIN
                if newPIN == "0000" {
                    errorMessage = "Choose a PIN other than 0000"
                    showError = true
                    isShaking = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        isShaking = false
                        newPIN = ""
                    }
                } else {
                    withAnimation { step = .confirm }
                }
            }
        } else {
            guard confirmPIN.count < 4 else { return }
            confirmPIN += digit
            // Don't auto-submit — wait for the user to tap the Enter button
        }
    }

    private func deleteDigit() {
        showError = false
        if step == .enterNew {
            if !newPIN.isEmpty { newPIN.removeLast() }
        } else {
            if !confirmPIN.isEmpty { confirmPIN.removeLast() }
        }
    }
}

#Preview {
    LoginView()
}
