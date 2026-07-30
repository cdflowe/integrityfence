import Foundation
import EventKit
import SwiftUI

@Observable
class CalendarSyncManager {
    static let shared = CalendarSyncManager()

    let eventStore = EKEventStore()

    var isAuthorized = false
    var authorizationStatus: EKAuthorizationStatus = .notDetermined
    var availableCalendars: [EKCalendar] = []
    var selectedCalendarIdentifier: String = ""
    var isSyncing = false
    var lastSyncDate: Date?
    var syncedEventCount: Int = 0
    var calendarEvents: [EKEvent] = []
    var errorMessage: String?

    /// Identifier tag appended to notes so we can tell "our" events from external ones
    private var appTag: String { "\n\n\u{2014} Synced from \(CompanyInfo.name)" }

    /// Map lead ID → calendar event identifier for dedup
    private var leadEventMap: [String: String] = [:]
    private let mapKey = "calSync_leadEventMap"

    // MARK: - Calendar Provider Detection

    enum CalendarProvider: String {
        case google = "Google Calendar"
        case outlook = "Outlook Calendar"
        case icloud = "iCloud Calendar"
        case local = "Calendar"

        var icon: String {
            switch self {
            case .google: return "g.circle.fill"
            case .outlook: return "envelope.fill"
            case .icloud: return "icloud.fill"
            case .local: return "calendar"
            }
        }

        var color: Color {
            switch self {
            case .google: return Color(red: 0.26, green: 0.52, blue: 0.96)
            case .outlook: return Color(red: 0.0, green: 0.47, blue: 0.84)
            case .icloud: return .blue
            case .local: return .green
            }
        }
    }

    var isGoogleConnected: Bool {
        !googleCalendars.isEmpty
    }

    var isOutlookConnected: Bool {
        !outlookCalendars.isEmpty
    }

    var connectedProviders: [CalendarProvider] {
        var providers: [CalendarProvider] = []
        if isGoogleConnected { providers.append(.google) }
        if isOutlookConnected { providers.append(.outlook) }
        if !iCloudCalendars.isEmpty { providers.append(.icloud) }
        let knownIDs = Set((googleCalendars + outlookCalendars + iCloudCalendars).map { $0.calendarIdentifier })
        let hasLocal = availableCalendars.contains { !knownIDs.contains($0.calendarIdentifier) }
        if hasLocal { providers.append(.local) }
        return providers
    }

    /// Determine which provider a calendar belongs to
    func provider(for calendar: EKCalendar) -> CalendarProvider {
        let srcTitle = calendar.source.title.lowercased()
        let calTitle = calendar.title.lowercased()
        if srcTitle.contains("gmail") || srcTitle.contains("google") || calTitle.contains("gmail") || calTitle.contains("google") {
            return .google
        }
        if srcTitle.contains("outlook") || srcTitle.contains("microsoft") || srcTitle.contains("hotmail") || srcTitle.contains("live.com") || srcTitle.contains("office365") ||
           calTitle.contains("outlook") || calTitle.contains("microsoft") {
            return .outlook
        }
        if calendar.source.sourceType == .calDAV && (srcTitle.contains("icloud") || srcTitle.contains("apple")) {
            return .icloud
        }
        if calendar.source.sourceType == .local {
            return .local
        }
        // CalDAV that isn't Google/Outlook/iCloud — try to categorize by exchange type
        if calendar.source.sourceType == .exchange {
            return .outlook
        }
        if calendar.source.sourceType == .calDAV {
            return .icloud
        }
        return .local
    }

    var googleCalendars: [EKCalendar] {
        availableCalendars.filter { provider(for: $0) == .google }
    }

    var outlookCalendars: [EKCalendar] {
        availableCalendars.filter { provider(for: $0) == .outlook }
    }

    var iCloudCalendars: [EKCalendar] {
        availableCalendars.filter { provider(for: $0) == .icloud }
    }

    var localCalendars: [EKCalendar] {
        availableCalendars.filter { provider(for: $0) == .local }
    }

    /// Grouped calendars for the picker
    var groupedCalendars: [(provider: CalendarProvider, calendars: [EKCalendar])] {
        var groups: [(CalendarProvider, [EKCalendar])] = []
        let google = googleCalendars
        let outlook = outlookCalendars
        let icloud = iCloudCalendars
        let local = localCalendars
        if !google.isEmpty { groups.append((.google, google)) }
        if !outlook.isEmpty { groups.append((.outlook, outlook)) }
        if !icloud.isEmpty { groups.append((.icloud, icloud)) }
        if !local.isEmpty { groups.append((.local, local)) }
        return groups
    }

    /// The provider of the currently selected calendar
    var selectedProvider: CalendarProvider {
        guard let cal = selectedCalendar else { return .local }
        return provider(for: cal)
    }

    var selectedCalendar: EKCalendar? {
        availableCalendars.first { $0.calendarIdentifier == selectedCalendarIdentifier }
    }

    init() {
        loadPersistedSettings()     // load saved calendar first
        checkAuthorization()        // then check auth (may call loadCalendars)
        observeExternalChanges()
    }

    // MARK: - Authorization

    func checkAuthorization() {
        authorizationStatus = EKEventStore.authorizationStatus(for: .event)
        isAuthorized = authorizationStatus == .fullAccess
        if isAuthorized {
            loadCalendars()
        }
    }

    func requestAccess() async {
        do {
            let granted: Bool
            if #available(iOS 17.0, *) {
                granted = try await eventStore.requestFullAccessToEvents()
            } else {
                granted = try await eventStore.requestAccess(to: .event)
            }
            await MainActor.run {
                isAuthorized = granted
                if granted {
                    loadCalendars()
                } else {
                    errorMessage = "Calendar access denied. Enable it in Settings > Privacy > Calendars."
                }
            }
        } catch {
            await MainActor.run {
                errorMessage = "Failed to request calendar access: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Calendars

    func loadCalendars() {
        availableCalendars = eventStore.calendars(for: .event)
            .sorted { $0.title < $1.title }

        // Only default if no valid calendar is selected
        let hasValidSelection = !selectedCalendarIdentifier.isEmpty
            && availableCalendars.contains(where: { $0.calendarIdentifier == selectedCalendarIdentifier })

        if !hasValidSelection {
            if let google = googleCalendars.first {
                selectedCalendarIdentifier = google.calendarIdentifier
            } else if let defaultCal = eventStore.defaultCalendarForNewEvents {
                selectedCalendarIdentifier = defaultCal.calendarIdentifier
            }
        }
    }

    // MARK: - Observe External Calendar Changes

    private func observeExternalChanges() {
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: eventStore, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.eventStore.refreshSourcesIfNecessary()
            self.loadCalendars()
            // Re-fetch events for whatever date is currently visible
            NotificationCenter.default.post(name: .calendarDidChange, object: nil)
        }
    }

    // MARK: - Fetch Events

    func fetchEvents(for date: Date) {
        guard isAuthorized else { return }

        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: date)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)!

        let predicate = eventStore.predicateForEvents(
            withStart: startOfDay,
            end: endOfDay,
            calendars: selectedCalendar != nil ? [selectedCalendar!] : nil
        )
        calendarEvents = eventStore.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
    }

    /// Fetch events for a date range (used for dot indicators on calendar)
    func fetchEvents(from start: Date, to end: Date) -> [EKEvent] {
        guard isAuthorized else { return [] }
        let predicate = eventStore.predicateForEvents(
            withStart: start, end: end,
            calendars: selectedCalendar != nil ? [selectedCalendar!] : nil
        )
        return eventStore.events(matching: predicate)
    }

    /// Dates in the given month that have at least one calendar event
    func datesWithEvents(in month: Date) -> Set<DateComponents> {
        let cal = Calendar.current
        guard let _ = cal.range(of: .day, in: .month, for: month),
              let startOfMonth = cal.date(from: cal.dateComponents([.year, .month], from: month)),
              let endOfMonth = cal.date(byAdding: .month, value: 1, to: startOfMonth)
        else { return [] }

        let events = fetchEvents(from: startOfMonth, to: endOfMonth)
        var result = Set<DateComponents>()
        for event in events {
            let comps = cal.dateComponents([.year, .month, .day], from: event.startDate)
            result.insert(comps)
        }
        return result
    }

    // MARK: - Sync Lead → Calendar

    /// Sync a single lead to the calendar. Returns true on success.
    @discardableResult
    func syncLeadToCalendar(_ lead: Lead) -> Bool {
        guard isAuthorized,
              let calendar = selectedCalendar ?? eventStore.defaultCalendarForNewEvents,
              let scheduledDate = lead.scheduledDate else {
            errorMessage = "No calendar selected or no date set"
            return false
        }

        let durationDays = LeadStore.durationDays(for: lead)
        let endDate: Date
        if durationDays > 1 {
            // Multi-day: all-day event spanning multiple days
            endDate = Calendar.current.date(byAdding: .day, value: durationDays, to: Calendar.current.startOfDay(for: scheduledDate)) ?? scheduledDate.addingTimeInterval(3600)
        } else {
            endDate = scheduledDate.addingTimeInterval(3600)
        }

        // Check if we already synced this lead — update instead of creating duplicate
        if let existingID = leadEventMap[lead.id.uuidString],
           let existing = eventStore.event(withIdentifier: existingID) {
            // Update existing event
            existing.title = "\(lead.entryType == .job ? "\u{1F477}" : "\u{1F3E1}") \(lead.entryType.rawValue): \(lead.name)"
            existing.notes = buildEventNotes(for: lead)
            if durationDays > 1 {
                existing.isAllDay = true
                existing.startDate = Calendar.current.startOfDay(for: scheduledDate)
                existing.endDate = endDate
            } else {
                existing.isAllDay = false
                existing.startDate = scheduledDate
                existing.endDate = endDate
            }
            existing.location = lead.address.isEmpty ? nil : lead.address
            do {
                try eventStore.save(existing, span: .thisEvent)
                return true
            } catch {
                errorMessage = "Failed to update event: \(error.localizedDescription)"
                return false
            }
        }

        // Create new event
        let event = EKEvent(eventStore: eventStore)
        event.title = "\(lead.entryType == .job ? "\u{1F477}" : "\u{1F3E1}") \(lead.entryType.rawValue): \(lead.name)"
        event.notes = buildEventNotes(for: lead)
        if durationDays > 1 {
            event.isAllDay = true
            event.startDate = Calendar.current.startOfDay(for: scheduledDate)
            event.endDate = endDate
        } else {
            event.startDate = scheduledDate
            event.endDate = endDate
        }
        if !lead.address.isEmpty {
            event.location = lead.address
        }
        event.calendar = calendar

        do {
            try eventStore.save(event, span: .thisEvent)
            leadEventMap[lead.id.uuidString] = event.eventIdentifier
            persistSettings()
            return true
        } catch {
            errorMessage = "Failed to save event: \(error.localizedDescription)"
            return false
        }
    }

    private func buildEventNotes(for lead: Lead) -> String {
        var notes = ""

        // Customer Info header
        notes += "━━━ CUSTOMER INFO ━━━\n"
        notes += "Customer: \(lead.name)\n"
        if !lead.phone.isEmpty { notes += "Phone: \(lead.phone)\n" }
        if !lead.address.isEmpty { notes += "Address: \(lead.address)\n" }
        notes += "Type: \(lead.entryType.rawValue)\n"

        // Job details
        notes += "\n━━━ JOB DETAILS ━━━\n"
        if !lead.fenceType.isEmpty { notes += "Fence: \(lead.fenceType)\n" }
        if !lead.crewName.isEmpty { notes += "Crew: \(lead.crewName)\n" }
        if !lead.engagementDuration.isEmpty { notes += "Duration: \(lead.engagementDuration)\n" }
        notes += "Status: \(lead.status.rawValue)\n"
        notes += "Source: \(lead.source.rawValue)\n"

        // Material parts list from linked bid
        if let bidID = lead.linkedBidID,
           let bid = BidsStore.shared.bids.first(where: { $0.id == bidID }) {
            notes += "\n━━━ MATERIAL PARTS LIST ━━━\n"
            notes += "Bid: \(bid.fenceDescription)\n"
            notes += "Date: \(bid.date.formatted(date: .abbreviated, time: .omitted))\n\n"

            for item in bid.itemsSummary {
                let qty = String(format: "%.0f", item.quantity)
                let price = String(format: "$%.2f", item.extendedPrice)
                notes += "• \(item.name) — Qty: \(qty) — \(price)\n"
            }

            notes += "\nMaterial: \(String(format: "$%.2f", bid.materialTotal))\n"
            notes += "Labor: \(String(format: "$%.2f", bid.laborTotal))\n"
            if bid.removalTotal > 0 {
                notes += "Removal: \(String(format: "$%.2f", bid.removalTotal))\n"
            }
            notes += "TOTAL: \(String(format: "$%.2f", bid.grandTotal))\n"
        }

        // User notes
        if !lead.notes.isEmpty {
            notes += "\n━━━ NOTES ━━━\n"
            notes += lead.notes + "\n"
        }

        notes += appTag
        return notes
    }

    func syncAllLeads(_ leads: [Lead]) {
        guard isAuthorized else {
            errorMessage = "Calendar access not authorized"
            return
        }

        isSyncing = true
        errorMessage = nil
        var count = 0

        for lead in leads where lead.scheduledDate != nil {
            if syncLeadToCalendar(lead) {
                count += 1
            }
        }

        syncedEventCount = count
        lastSyncDate = Date()
        isSyncing = false
        persistSettings()
    }

    // MARK: - Import External Calendar Events → Leads

    /// Check if an event was created by this app
    func isAppEvent(_ event: EKEvent) -> Bool {
        guard let notes = event.notes else { return false }
        return notes.contains("Synced from \(CompanyInfo.name)") || notes.contains("Synced from Integrity Fence")
    }

    /// Import external calendar events for a date as new leads
    func importExternalEvents(for date: Date, into leadStore: LeadStore) -> Int {
        fetchEvents(for: date)
        var imported = 0

        for event in calendarEvents {
            // Skip events we created
            if isAppEvent(event) { continue }

            // Skip if we already imported this event (check by title + date match)
            let alreadyExists = leadStore.leads.contains { lead in
                guard let scheduled = lead.scheduledDate else { return false }
                return lead.name == (event.title ?? "Untitled")
                    && Calendar.current.isDate(scheduled, equalTo: event.startDate, toGranularity: .minute)
            }
            if alreadyExists { continue }

            let lead = Lead(
                name: event.title ?? "Calendar Event",
                address: event.location ?? "",
                notes: event.notes ?? "",
                status: .scheduled,
                source: .manual,
                scheduledDate: event.startDate
            )
            leadStore.add(lead)
            imported += 1
        }

        return imported
    }

    /// Import all external events in a date range
    func importExternalEvents(from start: Date, to end: Date, into leadStore: LeadStore) -> Int {
        let events = fetchEvents(from: start, to: end)
        var imported = 0

        for event in events {
            if isAppEvent(event) { continue }

            let alreadyExists = leadStore.leads.contains { lead in
                guard let scheduled = lead.scheduledDate else { return false }
                return lead.name == (event.title ?? "Untitled")
                    && Calendar.current.isDate(scheduled, equalTo: event.startDate, toGranularity: .minute)
            }
            if alreadyExists { continue }

            let lead = Lead(
                name: event.title ?? "Calendar Event",
                address: event.location ?? "",
                notes: event.notes ?? "",
                status: .scheduled,
                source: .manual,
                scheduledDate: event.startDate
            )
            leadStore.add(lead)
            imported += 1
        }

        return imported
    }

    // MARK: - Persistence

    private func persistSettings() {
        UserDefaults.standard.set(selectedCalendarIdentifier, forKey: "calSync_selectedCalendar")
        if let date = lastSyncDate {
            UserDefaults.standard.set(date, forKey: "calSync_lastSync")
        }
        if let data = try? JSONEncoder().encode(leadEventMap) {
            UserDefaults.standard.set(data, forKey: mapKey)
        }
    }

    private func loadPersistedSettings() {
        selectedCalendarIdentifier = UserDefaults.standard.string(forKey: "calSync_selectedCalendar") ?? ""
        lastSyncDate = UserDefaults.standard.object(forKey: "calSync_lastSync") as? Date
        if let data = UserDefaults.standard.data(forKey: mapKey),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            leadEventMap = decoded
        }
    }

    func selectCalendar(_ calendar: EKCalendar) {
        selectedCalendarIdentifier = calendar.calendarIdentifier
        persistSettings()
    }
}

// MARK: - Notification for external calendar changes

extension Notification.Name {
    static let calendarDidChange = Notification.Name("calendarDidChange")
}
