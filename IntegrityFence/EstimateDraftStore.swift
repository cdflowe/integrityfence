import Foundation

// MARK: - Estimate Draft Store
// Caches in-progress estimate form data so users don't lose work when switching tabs.
// Drafts persist across tab switches and are cleared when the estimate is calculated.

@Observable
final class EstimateDraftStore {
    static let shared = EstimateDraftStore()

    private let defaults = UserDefaults.standard
    private let prefix = "estimateDraft_"

    private init() {}

    // MARK: - Draft Data Model

    struct DraftData: Codable {
        var customerName: String = ""
        var customerPhone: String = ""
        var jobAddress: String = ""
        var jobNotes: String = ""
        var sections: [DraftSection] = []
        var laborRateText: String = ""
        var removalText: String = ""
        var removalType: String = "Wood"
        var includeDisposal: Bool = true

        // Wood-specific
        var corners: Int = 0
        var singleGates: Int = 0
        var doubleGates: Int = 0
        var singleGateSwing: String = "Swing In"
        var doubleGateSwing: String = "Swing In"

        // Chain Link-specific
        var endPosts: Int = 0
        var walkGates: Int = 0
        var walkGateSwing: String = "Swing In"
        var doubleDriveGates: Int = 0
        var ddGateSwing: String = "Swing In"

        // Custom items
        var customItems: [DraftCustomItem] = []

        // Timestamp for staleness check
        var lastModified: Date = Date()

        var hasContent: Bool {
            !customerName.isEmpty ||
            !customerPhone.isEmpty ||
            !jobAddress.isEmpty ||
            !jobNotes.isEmpty ||
            sections.contains(where: { $0.footage > 0 }) ||
            corners > 0 || singleGates > 0 || doubleGates > 0 ||
            endPosts > 0 || walkGates > 0 || doubleDriveGates > 0 ||
            !customItems.isEmpty
        }
    }

    struct DraftSection: Codable, Identifiable {
        var id = UUID()
        var label: String
        var footage: Double
        var hasGate: Bool
        var gateType: String
    }

    struct DraftCustomItem: Codable, Identifiable {
        var id = UUID()
        var name: String = ""
        var quantity: Double = 1
        var unitPrice: Double = 0
    }

    // MARK: - Estimate Config (multi-section) Draft

    struct ConfigDraftData: Codable {
        var customerName: String = ""
        var customerPhone: String = ""
        var jobAddress: String = ""
        var jobNotes: String = ""
        var fenceSectionSummaries: [FenceSectionSummary] = []
        var lastModified: Date = Date()

        var hasContent: Bool {
            !customerName.isEmpty ||
            !customerPhone.isEmpty ||
            !jobAddress.isEmpty ||
            !fenceSectionSummaries.isEmpty
        }
    }

    struct FenceSectionSummary: Codable, Identifiable {
        var id = UUID()
        var category: String
        var totalFootage: Double
        var grandTotal: Double
        // We store the full EstimateSummary data so we can reconstruct
        var estimateJSON: Data?
    }

    // MARK: - Save / Load / Clear

    func save(_ draft: DraftData, forKey key: String) {
        var updated = draft
        updated.lastModified = Date()
        if let data = try? JSONEncoder().encode(updated) {
            defaults.set(data, forKey: "\(prefix)\(key)")
        }
    }

    func load(forKey key: String) -> DraftData? {
        guard let data = defaults.data(forKey: "\(prefix)\(key)"),
              let draft = try? JSONDecoder().decode(DraftData.self, from: data)
        else { return nil }

        // Discard drafts older than 24 hours
        if draft.lastModified.timeIntervalSinceNow < -86400 {
            clear(forKey: key)
            return nil
        }

        return draft.hasContent ? draft : nil
    }

    func clear(forKey key: String) {
        defaults.removeObject(forKey: "\(prefix)\(key)")
    }

    // Config draft (multi-section estimate)
    func saveConfig(_ draft: ConfigDraftData) {
        var updated = draft
        updated.lastModified = Date()
        if let data = try? JSONEncoder().encode(updated) {
            defaults.set(data, forKey: "\(prefix)config")
        }
    }

    func loadConfig() -> ConfigDraftData? {
        guard let data = defaults.data(forKey: "\(prefix)config"),
              let draft = try? JSONDecoder().decode(ConfigDraftData.self, from: data)
        else { return nil }

        if draft.lastModified.timeIntervalSinceNow < -86400 {
            clearConfig()
            return nil
        }

        return draft.hasContent ? draft : nil
    }

    func clearConfig() {
        defaults.removeObject(forKey: "\(prefix)config")
    }

    /// Clear ALL drafts (e.g. on logout)
    func clearAll() {
        let allKeys = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) }
        for key in allKeys {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - Helpers

    /// Convert FenceSection array to DraftSection array
    static func toDraftSections(_ sections: [FenceSection]) -> [DraftSection] {
        sections.map { DraftSection(id: $0.id, label: $0.label, footage: $0.footage, hasGate: $0.hasGate, gateType: $0.gateType) }
    }

    /// Convert DraftSection array back to FenceSection array
    static func toFenceSections(_ drafts: [DraftSection]) -> [FenceSection] {
        drafts.map { FenceSection(label: $0.label, footage: $0.footage, hasGate: $0.hasGate, gateType: $0.gateType) }
    }

    static func toDraftCustomItems(_ items: [CustomLineItem]) -> [DraftCustomItem] {
        items.map { DraftCustomItem(name: $0.name, quantity: $0.quantity, unitPrice: $0.unitPrice) }
    }

    static func toCustomLineItems(_ drafts: [DraftCustomItem]) -> [CustomLineItem] {
        drafts.map {
            var item = CustomLineItem()
            item.name = $0.name
            item.quantity = $0.quantity
            item.unitPrice = $0.unitPrice
            return item
        }
    }
}
