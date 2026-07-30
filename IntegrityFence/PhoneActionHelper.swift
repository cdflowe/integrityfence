import SwiftUI

// MARK: - Phone Action Helper

struct PhoneActionHelper {
    static func cleanNumber(_ phone: String) -> String {
        phone.replacingOccurrences(of: "[^0-9+]", with: "", options: .regularExpression)
    }

    static func call(_ phone: String) {
        let cleaned = cleanNumber(phone)
        if let telURL = URL(string: "tel:\(cleaned)") {
            UIApplication.shared.open(telURL)
        }
    }

    static func text(_ phone: String) {
        let cleaned = cleanNumber(phone)
        if let smsURL = URL(string: "sms:\(cleaned)") {
            UIApplication.shared.open(smsURL)
        }
    }
}

// MARK: - Phone Action Buttons View

/// Reusable call/text button pair for any phone number in the app
struct PhoneActionButtons: View {
    let phone: String
    var style: ButtonStyle = .inline

    enum ButtonStyle {
        case inline   // side-by-side small buttons
        case row      // full row with phone number displayed
    }

    var body: some View {
        switch style {
        case .inline:
            HStack(spacing: 12) {
                Button {
                    PhoneActionHelper.call(phone)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "phone.fill")
                            .font(.caption)
                        Text("Call")
                            .font(.caption)
                    }
                    .foregroundStyle(.green)
                }
                .buttonStyle(.plain)

                Button {
                    PhoneActionHelper.text(phone)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "message.fill")
                            .font(.caption)
                        Text("Text")
                            .font(.caption)
                    }
                    .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
            }

        case .row:
            HStack {
                Label("Phone", systemImage: "phone.fill")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(phone)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                HStack(spacing: 8) {
                    Button {
                        PhoneActionHelper.call(phone)
                    } label: {
                        Image(systemName: "phone.fill")
                            .font(.subheadline)
                            .foregroundStyle(.green)
                            .frame(width: 32, height: 32)
                            .background(.green.opacity(0.12))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        PhoneActionHelper.text(phone)
                    } label: {
                        Image(systemName: "message.fill")
                            .font(.subheadline)
                            .foregroundStyle(.blue)
                            .frame(width: 32, height: 32)
                            .background(.blue.opacity(0.12))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
