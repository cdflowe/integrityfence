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
        source = (try? c.decode(LeadSource.self, forKey: .source)) ?? .manual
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

    func leadsForWeek(_ date: Date, type: EntryType? = nil) -> [Lead] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: date)
        guard let weekStart = cal.dateInterval(of: .weekOfYear, for: today)?.start,
              let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) else { return [] }
        return leads.filter { lead in
            guard let scheduled = lead.scheduledDate else { return false }
            guard scheduled >= weekStart && scheduled < weekEnd else { return false }
            if let t = type { return lead.entryType == t }
            return true
        }.sorted { ($0.scheduledDate ?? .distantPast) < ($1.scheduledDate ?? .distantPast) }
    }

    func leadsForMonth(_ date: Date, type: EntryType? = nil) -> [Lead] {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: date)
        return leads.filter { lead in
            guard let scheduled = lead.scheduledDate else { return false }
            let lc = cal.dateComponents([.year, .month], from: scheduled)
            guard lc.year == comps.year && lc.month == comps.month else { return false }
            if let t = type { return lead.entryType == t }
            return true
        }.sorted { ($0.scheduledDate ?? .distantPast) < ($1.scheduledDate ?? .distantPast) }
    }

    func allLeads(type: EntryType? = nil) -> [Lead] {
        leads.filter { lead in
            if let t = type { return lead.entryType == t }
            return true
        }.sorted {
            ($0.scheduledDate ?? $0.createdDate) > ($1.scheduledDate ?? $1.createdDate)
        }
    }

    func add(_ lead: Lead) {
        leads.insert(lead, at: 0)
        save()
        CrewSyncManager.shared.syncLead(lead)
        if let profile = CustomerStore.shared.ensureProfile(
            name: lead.name, phone: lead.phone,
            address: lead.address, source: lead.entryType == .job ? "Job" : "Lead"
        ) {
            CustomerStore.shared.linkLead(lead.id, to: profile.id)
        }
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
