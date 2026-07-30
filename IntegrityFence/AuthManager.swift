import SwiftUI

enum UserRole: String, CaseIterable {
    case lead = "Lead"
    case crew = "Crew"

    var icon: String {
        switch self {
        case .lead: return "person.badge.key.fill"
        case .crew: return "person.fill"
        }
    }

    var color: Color {
        switch self {
        case .lead: return Theme.orange
        case .crew: return .blue
        }
    }
}

@Observable
class AuthManager {
    static let shared = AuthManager()

    init() {
        // Restore last role from previous session
        if let savedRole = UserDefaults.standard.string(forKey: "auth_currentRole"),
           let role = UserRole(rawValue: savedRole) {
            currentRole = role
        } else {
            currentRole = .crew
        }
    }

    private(set) var currentRole: UserRole? {
        didSet {
            if let role = currentRole {
                UserDefaults.standard.set(role.rawValue, forKey: "auth_currentRole")
            } else {
                UserDefaults.standard.removeObject(forKey: "auth_currentRole")
            }
        }
    }
    var isLoggedIn: Bool { currentRole != nil }

    var leadPIN: String {
        get { UserDefaults.standard.string(forKey: "leadPIN") ?? "0000" }
        set {
            UserDefaults.standard.set(newValue, forKey: "leadPIN")
            CrewSyncManager.shared.syncPINsToFirebase()
        }
    }

    private(set) var hasSetAdminPIN: Bool = UserDefaults.standard.bool(forKey: "hasSetAdminPIN")

    func markAdminPINSet() {
        hasSetAdminPIN = true
        UserDefaults.standard.set(true, forKey: "hasSetAdminPIN")
    }

    /// True when a lead just logged in and hasn't set a custom admin PIN yet
    var needsAdminPINSetup: Bool {
        currentRole == .lead && !hasSetAdminPIN
    }

    var crewPIN: String {
        get { UserDefaults.standard.string(forKey: "crewPIN") ?? "0000" }
        set {
            UserDefaults.standard.set(newValue, forKey: "crewPIN")
            CrewSyncManager.shared.syncPINsToFirebase()
        }
    }

    var crewPINEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "crewPINEnabled") as? Bool ?? false }
        set {
            UserDefaults.standard.set(newValue, forKey: "crewPINEnabled")
            CrewSyncManager.shared.syncPINsToFirebase()
        }
    }

    func login(pin: String) -> Bool {
        if pin == leadPIN {
            currentRole = .lead
            return true
        }
        return false
    }

    func logout() {
        currentRole = .crew
    }

    // MARK: - Permission Checks

    var canViewCosts: Bool { currentRole == .lead }
    var canGenerateEstimates: Bool { currentRole == .lead }
    var canViewDashboard: Bool { currentRole == .lead }
    var canViewBids: Bool { currentRole != nil }
    var canViewSettings: Bool { currentRole != nil }
    var canUploadPrices: Bool { currentRole == .lead }
}
