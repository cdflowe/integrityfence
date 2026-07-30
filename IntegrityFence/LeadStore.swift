import Foundation

// MARK: - Lead Model

enum LeadStatus: String, Codable, CaseIterable {
    case new = "New"
    case contacted = "Contacted"
    case scheduled = "Scheduled"
    case estimated = "Estimated"
    case won = "Won"
    case lost = "Lost"

    var color: String {
        switch self {
        case .new: return "blue"
        case .contacted: return "orange"
        case .scheduled: return "purple"
        case .estimated: return "teal"
        case .won: return "green"
        case .lost: return "red"
        }
    }

    var icon: String {
        switch self {
        case .new: return "bell.badge.fill"
        case .contacted: return "phone.fill"
        case .scheduled: return "calendar.badge.clock"
        case .estimated: return "doc.text.fill"
        case .won: return "checkmark.seal.fill"
        case .lost: return "xmark.circle.fill"
        }
    }
}

enum LeadSource: String, Codable, CaseIterable {
    case metaMessenger = "Meta Messenger"
    case phone = "Phone Call"
    case referral = "Referral"
    case walkIn = "Walk-In"
    case website = "Website"
    case manual = "Manual Entry"
}

enum EntryType: String, CaseIterable {
    case lead = "Lead"
    case job = "Job"

    var icon: String {
        switch self {
        case .lead: return "person.fill"
        case .job: return "hammer.fill"
        }
    }
}

// Custom Codable for backward compatibility: decode old "Crew" values as .job
extension EntryType: Codable {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "Lead": self = .lead
        case "Job": self = .job
        case "Crew": self = .job   // migrate old data
        default: self = .lead
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

struct Lead: Codable, Identifiable, Equatable, Hashable {
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    let id: UUID
    var name: String
    var phone: String
    var address: String
    var notes: String
    var status: LeadStatus
    var source: LeadSource
    var fenceType: String
    var scheduledDate: Date?
    var createdDate: Date
    var estimateTotal: Double?
    var entryType: EntryType
    var crewName: String
    var engagementDuration: String   // e.g. "2 hours", "Half day", "Full day", "3 days"
    var linkedBidID: UUID?           // links to a SavedBid for jobs

    init(name: String, phone: String = "", address: String = "", notes: String = "",
         status: LeadStatus = .new, source: LeadSource = .manual,
         fenceType: String = "", scheduledDate: Date? = nil, estimateTotal: Double? = nil,
         entryType: EntryType = .lead, crewName: String = "", engagementDuration: String = "",
         linkedBidID: UUID? = nil) {
        self.id = UUID()
        self.name = name
        self.phone = phone
        self.address = address
        self.notes = notes
        self.status = status
        self.source = source
        self.fenceType = fenceType
        self.scheduledDate = scheduledDate
        self.createdDate = Date()
        self.estimateTotal = estimateTotal
        self.entryType = entryType
        self.crewName = crewName
        self.engagementDuration = engagementDuration
        self.linkedBidID = linkedBidID
    }

    // Codable with defaults for backward compatibility
    enum CodingKeys: String, CodingKey {
        case id, name, phone, address, notes, status, source, fenceType
        case scheduledDate, createdDate, estimateTotal
        case entryType, crewName, engagementDuration, linkedBidID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        phone = try c.decode(String.self, forKey: .phone)
        address = try c.decode(String.self, forKey: .address)
        notes = try c.decode(String.self, forKey: .notes)
        status = try c.decode(LeadStatus.self, forKey: .status)
        source = try c.decode(LeadSource.self, forKey: .source)
        fenceType = try c.decode(String.self, forKey: .fenceType)
        scheduledDate = try c.decodeIfPresent(Date.self, forKey: .scheduledDate)
        createdDate = try c.decode(Date.self, forKey: .createdDate)
        estimateTotal = try c.decodeIfPresent(Double.self, forKey: .estimateTotal)
        entryType = (try? c.decode(EntryType.self, forKey: .entryType)) ?? .lead
        crewName = (try? c.decode(String.self, forKey: .crewName)) ?? ""
        engagementDuration = (try? c.decode(String.self, forKey: .engagementDuration)) ?? ""
        linkedBidID = try? c.decodeIfPresent(UUID.self, forKey: .linkedBidID)
    }
}

// MARK: - Lead Store

@Observable
class LeadStore {
    static let shared = LeadStore()
    var leads: [Lead] = []
    private let key = "savedLeads"

    init() { load() }

    var newLeads: [Lead] {
        leads.filter { $0.status == .new }
    }

    var scheduledLeads: [Lead] {
        leads.filter { $0.status == .scheduled && $0.scheduledDate != nil }
    }

    var activeLeads: [Lead] {
        leads.filter { $0.status != .won && $0.status != .lost }
    }

    /// Leads that haven't progressed past .new or .contacted and have exceeded the response SLA
    var overdueLeads: [Lead] {
        let slaHours = AppSettings.shared.leadResponseTimeHours
        let cutoff = Date().addingTimeInterval(-slaHours * 3600)
        return leads.filter { lead in
            (lead.status == .new || lead.status == .contacted) &&
            lead.createdDate < cutoff
        }
    }

    /// Count of leads needing attention (overdue only — not freshly created)
    var attentionCount: Int {
        overdueLeads.count
    }

    /// Time elapsed since lead was created, formatted
    static func timeElapsed(since date: Date) -> String {
        let interval = Date().timeIntervalSince(date)
        let minutes = Int(interval / 60)
        if minutes < 60 { return "\(minutes)m" }
        let hours = Int(interval / 3600)
        if hours < 24 { return "\(hours)h" }
        let days = Int(interval / 86400)
        return "\(days)d"
    }

    /// Check if a specific lead is overdue based on the SLA
    static func isOverdue(_ lead: Lead) -> Bool {
        guard lead.status == .new || lead.status == .contacted else { return false }
        let slaHours = AppSettings.shared.leadResponseTimeHours
        let cutoff = Date().addingTimeInterval(-slaHours * 3600)
        return lead.createdDate < cutoff
    }

    var leadEntries: [Lead] {
        leads.filter { $0.entryType == .lead }
    }

    var jobEntries: [Lead] {
        leads.filter { $0.entryType == .job }
    }

    /// Number of days this lead spans based on its engagement duration
    static func durationDays(for lead: Lead) -> Int {
        switch lead.engagementDuration {
        case "2 Days": return 2
        case "3 Days": return 3
        case "1 Week": return 7
        default: return 1
        }
    }

    func leadsForDate(_ date: Date) -> [Lead] {
        let cal = Calendar.current
        return leads.filter { lead in
            guard let scheduled = lead.scheduledDate else { return false }
            let days = LeadStore.durationDays(for: lead)
            if days <= 1 {
                return cal.isDate(scheduled, inSameDayAs: date)
            }
            // Multi-day: check if date falls within the span
            let startDay = cal.startOfDay(for: scheduled)
            guard let endDay = cal.date(byAdding: .day, value: days, to: startDay) else {
                return cal.isDate(scheduled, inSameDayAs: date)
            }
            let checkDay = cal.startOfDay(for: date)
            return checkDay >= startDay && checkDay < endDay
        }.sorted { ($0.scheduledDate ?? .distantPast) < ($1.scheduledDate ?? .distantPast) }
    }

    func leadsForDate(_ date: Date, type: EntryType?) -> [Lead] {
        leadsForDate(date).filter { entry in
            guard let t = type else { return true }
            return entry.entryType == t
        }
    }

    func leadsForMonth(_ date: Date) -> [Lead] {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: date)
        return leads.filter { lead in
            guard let scheduled = lead.scheduledDate else { return false }
            let lc = cal.dateComponents([.year, .month], from: scheduled)
            return lc.year == comps.year && lc.month == comps.month
        }.sorted { ($0.scheduledDate ?? .distantPast) < ($1.scheduledDate ?? .distantPast) }
    }

    func add(_ lead: Lead) {
        leads.insert(lead, at: 0)
        save()
        CrewSyncManager.shared.syncLead(lead)
    }

    func update(_ lead: Lead) {
        if let idx = leads.firstIndex(where: { $0.id == lead.id }) {
            leads[idx] = lead
            save()
            CrewSyncManager.shared.syncLead(lead)
        }
    }

    func delete(_ lead: Lead) {
        leads.removeAll { $0.id == lead.id }
        save()
        CrewSyncManager.shared.deleteSyncedLead(lead.id)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(leads) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// Save locally without triggering cloud sync (used for incoming remote changes)
    func saveWithoutSync() {
        if let data = try? JSONEncoder().encode(leads) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([Lead].self, from: data)
        else { return }
        leads = decoded
    }
}

// MARK: - Meta Messenger Settings

@Observable
class MetaMessengerSettings {
    static let shared = MetaMessengerSettings()

    var isConnected: Bool {
        didSet { UserDefaults.standard.set(isConnected, forKey: "meta_connected") }
    }
    var pageID: String {
        didSet { UserDefaults.standard.set(pageID, forKey: "meta_pageID") }
    }
    var pageName: String {
        didSet { UserDefaults.standard.set(pageName, forKey: "meta_pageName") }
    }
    var accessToken: String {
        didSet { KeychainHelper.save(accessToken, forKey: "meta_accessToken") }
    }
    var lastSyncDate: Date? {
        didSet {
            if let date = lastSyncDate {
                UserDefaults.standard.set(date, forKey: "meta_lastSync")
            }
        }
    }
    var autoImport: Bool {
        didSet { UserDefaults.standard.set(autoImport, forKey: "meta_autoImport") }
    }

    init() {
        isConnected = UserDefaults.standard.bool(forKey: "meta_connected")
        pageID = UserDefaults.standard.string(forKey: "meta_pageID") ?? ""
        pageName = UserDefaults.standard.string(forKey: "meta_pageName") ?? ""
        // Migrate token from UserDefaults to Keychain if needed
        if let legacyToken = UserDefaults.standard.string(forKey: "meta_accessToken"), !legacyToken.isEmpty {
            KeychainHelper.save(legacyToken, forKey: "meta_accessToken")
            UserDefaults.standard.removeObject(forKey: "meta_accessToken")
        }
        accessToken = KeychainHelper.load(forKey: "meta_accessToken") ?? ""
        lastSyncDate = UserDefaults.standard.object(forKey: "meta_lastSync") as? Date
        autoImport = UserDefaults.standard.bool(forKey: "meta_autoImport")
    }

    func disconnect() {
        isConnected = false
        pageID = ""
        pageName = ""
        accessToken = ""
        KeychainHelper.delete(forKey: "meta_accessToken")
        lastSyncDate = nil
        autoImport = false
    }
}

// MARK: - Messaging Settings

@Observable
class MessagingSettings {
    static let shared = MessagingSettings()

    var defaultLeadMessage: String {
        didSet { UserDefaults.standard.set(defaultLeadMessage, forKey: "msg_defaultLeadMessage") }
    }
    var defaultCrewMessage: String {
        didSet { UserDefaults.standard.set(defaultCrewMessage, forKey: "msg_defaultCrewMessage") }
    }

    init() {
        defaultLeadMessage = UserDefaults.standard.string(forKey: "msg_defaultLeadMessage") ?? "Hi {name}, this is \(CompanyInfo.name). Thank you for your interest! We look forward to working with you."
        defaultCrewMessage = UserDefaults.standard.string(forKey: "msg_defaultCrewMessage") ?? "Hi {name}, you have a job scheduled. Please confirm availability."
    }

    /// Build a personalized message for a lead/crew member
    func buildMessage(for lead: Lead) -> String {
        let template = lead.entryType == .job ? defaultCrewMessage : defaultLeadMessage
        var msg = template
            .replacingOccurrences(of: "{name}", with: lead.name)
            .replacingOccurrences(of: "{address}", with: lead.address)
            .replacingOccurrences(of: "{fence}", with: lead.fenceType)
            .replacingOccurrences(of: "{crew}", with: lead.crewName)
        if let date = lead.scheduledDate {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            msg = msg.replacingOccurrences(of: "{date}", with: formatter.string(from: date))
        } else {
            msg = msg.replacingOccurrences(of: "{date}", with: "TBD")
        }
        return msg
    }
}
