import SwiftUI
import EventKit

// MARK: - Schedule View (formerly LeadsView)

struct ScheduleView: View {
    @State private var leadStore = LeadStore.shared
    @State private var calendarSync = CalendarSyncManager.shared
    @State private var selectedDate = Date()
    @State private var showAddEntry = false
    @State private var editingLead: Lead?
    @State private var filterTab: ScheduleFilter = .all
    @State private var showSyncAlert = false
    @State private var syncResultMessage = ""
    @State private var showCalendarEvents = true
    @State private var prefilledDate: Date?
    @State private var prefilledEntryType: EntryType = .lead
    @State private var showExportSheet = false
    @State private var exportURL: IdentifiableURL?
    @State private var timeRange: TimeRange = .today

    enum TimeRange: String, CaseIterable {
        case today = "Today"
        case week = "Week"
        case month = "Month"
        case all = "All"
    }

    enum ScheduleFilter: String, CaseIterable {
        case all = "All"
        case lead = "Lead"
        case job = "Job"

        var entryType: EntryType? {
            switch self {
            case .all: return nil
            case .lead: return .lead
            case .job: return .job
            }
        }
    }

    private var filteredForDate: [Lead] {
        leadStore.leadsForDate(selectedDate, type: filterTab.entryType)
    }

    private var filteredForRange: [Lead] {
        switch timeRange {
        case .today:
            return leadStore.leadsForDate(selectedDate, type: filterTab.entryType)
        case .week:
            return leadStore.leadsForWeek(selectedDate, type: filterTab.entryType)
        case .month:
            return leadStore.leadsForMonth(selectedDate, type: filterTab.entryType)
        case .all:
            return leadStore.allLeads(type: filterTab.entryType)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Header
                HStack(spacing: 10) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.orange)
                    Text("Schedule")
                        .font(.title3)
                        .fontWeight(.bold)
                    Spacer()
                    Text(selectedDate, style: .date)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .background(Theme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal)
                .padding(.top, 8)

                // Calendar sync bar
                calendarSyncBar

                // Filter tabs: All / Lead / Crew
                filterBar

                // Date picker
                DatePicker("", selection: $selectedDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(Theme.orange)
                    .padding(.horizontal)
                    .onChange(of: selectedDate) { _, newDate in
                        refreshForDate(newDate)
                    }

                // Add entry buttons
                addEntryButtons

                Divider().padding(.horizontal)

                // Google Calendar events
                if showCalendarEvents && calendarSync.isAuthorized && !calendarSync.calendarEvents.isEmpty {
                    calendarEventsSection
                }

                // Time range picker
                timeRangePicker

                // Entries for selected range (filtered by All/Lead/Crew)
                rangeEntriesSection
            }
            .padding(.bottom, 32)
        }
        .background(Theme.background)
        .navigationTitle("Schedule")
        .navigationBarTitleDisplayMode(.inline)
        .hamburgerMenu()
        .onAppear {
            refreshForDate(selectedDate)
        }
        .onReceive(NotificationCenter.default.publisher(for: .calendarDidChange)) { _ in
            refreshForDate(selectedDate)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            refreshForDate(selectedDate)
        }
        .sheet(isPresented: $showAddEntry) {
            ScheduleEntryFormView(title: "New Entry", prefilledDate: prefilledDate, prefilledEntryType: prefilledEntryType) { newLead in
                leadStore.add(newLead)
                if newLead.scheduledDate != nil && calendarSync.isAuthorized {
                    calendarSync.syncLeadToCalendar(newLead)
                    refreshForDate(selectedDate)
                }
            }
        }
        .sheet(item: $editingLead) { lead in
            ScheduleEntryFormView(title: "Edit Entry", existingLead: lead) { updated in
                leadStore.update(updated)
                if updated.scheduledDate != nil && calendarSync.isAuthorized {
                    calendarSync.syncLeadToCalendar(updated)
                    refreshForDate(selectedDate)
                }
            }
        }
        .sheet(item: $exportURL) { item in
            ShareSheet(items: [item.url])
        }
        .alert("Sync Complete", isPresented: $showSyncAlert) {
            Button("OK") {}
        } message: {
            Text(syncResultMessage)
        }
    }

    // MARK: - Filter Bar (All / Lead / Crew)

    private var filterBar: some View {
        HStack(spacing: 0) {
            ForEach(ScheduleFilter.allCases, id: \.self) { filter in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { filterTab = filter }
                } label: {
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: iconFor(filter))
                                .font(.system(size: 13))
                            Text(filter.rawValue)
                                .font(.subheadline)
                                .fontWeight(filterTab == filter ? .bold : .medium)

                            if filter == .lead {
                                let count = leadStore.newLeads.filter { $0.entryType == .lead }.count
                                if count > 0 {
                                    Text("\(count)")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 18, height: 18)
                                        .background(.red)
                                        .clipShape(Circle())
                                }
                            }
                        }
                        .foregroundStyle(filterTab == filter ? colorFor(filter) : .secondary)

                        Rectangle()
                            .fill(filterTab == filter ? colorFor(filter) : Color.clear)
                            .frame(height: 2)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal)
    }

    private func iconFor(_ filter: ScheduleFilter) -> String {
        switch filter {
        case .all: return "calendar"
        case .lead: return "person.fill"
        case .job: return "hammer.fill"
        }
    }

    private func colorFor(_ filter: ScheduleFilter) -> Color {
        switch filter {
        case .all: return Theme.orange
        case .lead: return .blue
        case .job: return .green
        }
    }

    // MARK: - Add Entry Button

    private var addEntryButtons: some View {
        Button {
            prefilledDate = selectedDate
            prefilledEntryType = .lead
            showAddEntry = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 16))
                Text("Schedule Entry")
                    .font(.subheadline)
                    .fontWeight(.semibold)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Theme.orange)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .padding(.horizontal)
    }

    // MARK: - Calendar Sync Bar

    private var calendarSyncBar: some View {
        VStack(spacing: 0) {
            if calendarSync.isAuthorized {
                HStack(spacing: 10) {
                    Image(systemName: "calendar.badge.checkmark")
                        .font(.system(size: 16))
                        .foregroundStyle(calendarSync.isGoogleConnected ? Color(red: 0.26, green: 0.52, blue: 0.96) : .green)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(calendarSync.isGoogleConnected ? "Google Calendar" : "Calendar")
                                .font(.caption).fontWeight(.bold)
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.green)
                        }
                        if let cal = calendarSync.selectedCalendar {
                            Text(cal.title)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    Button {
                        showCalendarEvents.toggle()
                    } label: {
                        Image(systemName: showCalendarEvents ? "eye.fill" : "eye.slash")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .frame(width: 30, height: 30)
                    }

                    Button {
                        performSync()
                    } label: {
                        HStack(spacing: 4) {
                            if calendarSync.isSyncing {
                                ProgressView()
                                    .scaleEffect(0.7)
                                    .tint(.white)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 12, weight: .bold))
                            }
                            Text("Sync")
                                .font(.caption).fontWeight(.bold)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(calendarSync.isGoogleConnected ? Color(red: 0.26, green: 0.52, blue: 0.96) : Theme.orange)
                        .clipShape(Capsule())
                    }
                    .disabled(calendarSync.isSyncing)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal)

                if let lastSync = calendarSync.lastSyncDate {
                    HStack {
                        Spacer()
                        Text("Last synced: \(lastSync.formatted(date: .abbreviated, time: .shortened))")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 2)
                }
            } else {
                Button {
                    Task {
                        await calendarSync.requestAccess()
                        if calendarSync.isAuthorized {
                            refreshForDate(selectedDate)
                        }
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "calendar.badge.plus")
                            .font(.system(size: 18))
                            .foregroundStyle(Theme.orange)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Connect Calendar")
                                .font(.subheadline).fontWeight(.semibold)
                            Text("Sync schedule with Google Calendar")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Theme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Theme.orange.opacity(0.3), lineWidth: 1)
                    )
                }
                .padding(.horizontal)
            }
        }
    }

    // MARK: - Calendar Events Section

    private var calendarEventsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.system(size: 12))
                        .foregroundStyle(calendarSync.isGoogleConnected ? Color(red: 0.26, green: 0.52, blue: 0.96) : Theme.orange)
                    Text("Calendar Events")
                        .font(.headline)
                }
                Spacer()
                Text("\(calendarSync.calendarEvents.count) events")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)

            LazyVStack(spacing: 10) {
                ForEach(calendarSync.calendarEvents, id: \.eventIdentifier) { event in
                    CalendarEventCard(event: event, isAppEvent: calendarSync.isAppEvent(event))
                }
            }
            .padding(.horizontal)
        }
    }

    // MARK: - Time Range Picker

    private var timeRangePicker: some View {
        Picker("Time Range", selection: $timeRange) {
            ForEach(TimeRange.allCases, id: \.self) { range in
                Text(range.rawValue).tag(range)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
    }

    // MARK: - Range Entries Section

    private var rangeHeaderText: String {
        switch timeRange {
        case .today:
            return selectedDate.formatted(date: .abbreviated, time: .omitted)
        case .week:
            return "This Week"
        case .month:
            let fmt = DateFormatter()
            fmt.dateFormat = "MMMM yyyy"
            return fmt.string(from: selectedDate)
        case .all:
            return "All Scheduled"
        }
    }

    private var emptyMessage: String {
        switch timeRange {
        case .today: return "Nothing scheduled for this date"
        case .week: return "Nothing scheduled this week"
        case .month: return "Nothing scheduled this month"
        case .all: return "No scheduled leads or jobs"
        }
    }

    private var rangeEntriesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(rangeHeaderText)
                    .font(.headline)
                Spacer()
                if !filteredForRange.isEmpty {
                    Text("\(filteredForRange.count) entr\(filteredForRange.count == 1 ? "y" : "ies")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal)

            if filteredForRange.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "calendar")
                        .font(.system(size: 48))
                        .foregroundStyle(.tertiary)
                    Text(emptyMessage)
                        .foregroundStyle(.secondary)
                    Text("Tap Schedule Entry above to add one")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(filteredForRange) { lead in
                        ScheduleCard(lead: lead, isNew: lead.status == .new) {
                            editingLead = lead
                        } onDelete: {
                            leadStore.delete(lead)
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    // MARK: - Actions

    private func refreshForDate(_ date: Date) {
        if calendarSync.isAuthorized {
            calendarSync.fetchEvents(for: date)
        }
    }

    private func performSync() {
        calendarSync.isSyncing = true

        calendarSync.syncAllLeads(leadStore.scheduledLeads)

        let cal = Calendar.current
        let startOfMonth = cal.date(from: cal.dateComponents([.year, .month], from: selectedDate))!
        let endOfMonth = cal.date(byAdding: .month, value: 1, to: startOfMonth)!
        let imported = calendarSync.importExternalEvents(from: startOfMonth, to: endOfMonth, into: leadStore)

        var parts: [String] = []
        if calendarSync.syncedEventCount > 0 {
            parts.append("Pushed \(calendarSync.syncedEventCount) entries to \(calendarSync.selectedCalendar?.title ?? "Calendar")")
        }
        if imported > 0 {
            parts.append("Imported \(imported) new event\(imported == 1 ? "" : "s") from calendar")
        }
        if parts.isEmpty {
            parts.append("Everything is up to date")
        }

        if let error = calendarSync.errorMessage {
            syncResultMessage = error
        } else {
            syncResultMessage = parts.joined(separator: "\n")
        }

        calendarSync.isSyncing = false
        showSyncAlert = true
        refreshForDate(selectedDate)
    }

    private func statusColor(_ status: LeadStatus) -> Color {
        switch status {
        case .new: return .blue
        case .contacted: return .orange
        case .scheduled: return .purple
        case .estimated: return .teal
        case .won: return .green
        case .lost: return .red
        }
    }

    // MARK: - Export Monthly Job List

    private func exportMonthlyJobList() -> URL? {
        let jobs = leadStore.leadsForMonth(selectedDate)
        guard !jobs.isEmpty else { return nil }

        let dateFmt = DateFormatter()
        dateFmt.dateStyle = .short

        let timeFmt = DateFormatter()
        timeFmt.timeStyle = .short

        let monthFmt = DateFormatter()
        monthFmt.dateFormat = "MMMM yyyy"
        let monthName = monthFmt.string(from: selectedDate)

        func escapeXML(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;")
             .replacingOccurrences(of: "<", with: "&lt;")
             .replacingOccurrences(of: ">", with: "&gt;")
             .replacingOccurrences(of: "\"", with: "&quot;")
        }

        var rows = ""
        // Header
        let headers = ["Date", "Time", "Type", "Customer", "Address", "Fence Type", "Duration", "Crew", "Status", "Estimate"]
        rows += "<Row>"
        for h in headers {
            rows += "<Cell ss:StyleID=\"header\"><Data ss:Type=\"String\">\(h)</Data></Cell>"
        }
        rows += "</Row>\n"

        // Data rows
        for job in jobs {
            let dateStr = job.scheduledDate != nil ? dateFmt.string(from: job.scheduledDate!) : ""
            let timeStr = job.scheduledDate != nil ? timeFmt.string(from: job.scheduledDate!) : ""
            let estimate = job.estimateTotal.map { String(format: "%.2f", $0) } ?? ""

            rows += "<Row>"
            rows += "<Cell><Data ss:Type=\"String\">\(escapeXML(dateStr))</Data></Cell>"
            rows += "<Cell><Data ss:Type=\"String\">\(escapeXML(timeStr))</Data></Cell>"
            rows += "<Cell><Data ss:Type=\"String\">\(escapeXML(job.entryType.rawValue))</Data></Cell>"
            rows += "<Cell><Data ss:Type=\"String\">\(escapeXML(job.name))</Data></Cell>"
            rows += "<Cell><Data ss:Type=\"String\">\(escapeXML(job.address))</Data></Cell>"
            rows += "<Cell><Data ss:Type=\"String\">\(escapeXML(job.fenceType))</Data></Cell>"
            rows += "<Cell><Data ss:Type=\"String\">\(escapeXML(job.engagementDuration))</Data></Cell>"
            rows += "<Cell><Data ss:Type=\"String\">\(escapeXML(job.crewName))</Data></Cell>"
            rows += "<Cell><Data ss:Type=\"String\">\(escapeXML(job.status.rawValue))</Data></Cell>"
            rows += "<Cell><Data ss:Type=\"Number\">\(estimate)</Data></Cell>"
            rows += "</Row>\n"
        }

        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <?mso-application progid="Excel.Sheet"?>
        <Workbook xmlns="urn:schemas-microsoft-com:office:spreadsheet"
         xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet">
        <Styles>
        <Style ss:ID="header">
          <Font ss:Bold="1" ss:Size="11"/>
          <Interior ss:Color="#F28C28" ss:Pattern="Solid"/>
          <Font ss:Color="#FFFFFF" ss:Bold="1"/>
        </Style>
        </Styles>
        <Worksheet ss:Name="Job List - \(escapeXML(monthName))">
        <Table>
        <Column ss:Width="80"/>
        <Column ss:Width="70"/>
        <Column ss:Width="60"/>
        <Column ss:Width="150"/>
        <Column ss:Width="200"/>
        <Column ss:Width="100"/>
        <Column ss:Width="100"/>
        <Column ss:Width="120"/>
        <Column ss:Width="80"/>
        <Column ss:Width="80"/>
        \(rows)
        </Table>
        </Worksheet>
        </Workbook>
        """

        let fileName = "JobList_\(monthName.replacingOccurrences(of: " ", with: "_")).xls"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try? xml.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

// MARK: - Schedule Card

struct ScheduleCard: View {
    let lead: Lead
    var isNew: Bool = false
    let onTap: () -> Void
    var onDelete: (() -> Void)?
    @State private var offset: CGFloat = 0
    @State private var showDeleteConfirm = false

    var body: some View {
        ZStack(alignment: .trailing) {
            // Delete button behind the card
            if offset < -20 {
                Button {
                    showDeleteConfirm = true
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "trash.fill")
                            .font(.title3)
                        Text("Delete")
                            .font(.caption2)
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(.white)
                    .frame(width: 80)
                    .frame(maxHeight: .infinity)
                    .background(.red)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }

            cardContent
                .offset(x: offset)
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            if value.translation.width < 0 {
                                offset = max(value.translation.width, -90)
                            } else if offset < 0 {
                                offset = min(0, offset + value.translation.width)
                            }
                        }
                        .onEnded { value in
                            withAnimation(.spring(response: 0.3)) {
                                offset = value.translation.width < -45 ? -85 : 0
                            }
                        }
                )
        }
        .alert("Delete Entry?", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) {
                withAnimation { onDelete?() }
            }
            Button("Cancel", role: .cancel) {
                withAnimation(.spring(response: 0.3)) { offset = 0 }
            }
        } message: {
            Text("\(lead.name) will be permanently removed.")
        }
    }

    private var cardContent: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    // Entry type badge
                    HStack(spacing: 4) {
                        Image(systemName: lead.entryType.icon)
                            .font(.system(size: 10))
                        Text(lead.entryType.rawValue)
                            .font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(lead.entryType == .job ? .green : .blue)
                    .clipShape(Capsule())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(lead.name)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary)
                        if !lead.phone.isEmpty {
                            HStack(spacing: 6) {
                                Text(lead.phone)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                PhoneActionButtons(phone: lead.phone)
                            }
                        }
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 4) {
                        statusBadge
                        if let date = lead.scheduledDate {
                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                if !lead.address.isEmpty {
                    Button {
                        openAddressInMaps(lead.address)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "map.fill")
                                .font(.system(size: 10))
                            Text(lead.address)
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .foregroundStyle(.blue)
                    }
                }

                HStack {
                    // Source
                    HStack(spacing: 4) {
                        Image(systemName: sourceIcon)
                            .font(.system(size: 10))
                        Text(lead.source.rawValue)
                            .font(.caption2)
                    }
                    .foregroundStyle(.tertiary)

                    if !lead.fenceType.isEmpty {
                        Text("\u{2022}")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Text(lead.fenceType)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

                    Spacer()

                    // Crew name
                    if !lead.crewName.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "person.3.sequence.fill")
                                .font(.system(size: 9))
                            Text(lead.crewName)
                                .font(.caption2)
                                .fontWeight(.medium)
                        }
                        .foregroundStyle(.green)
                    }

                    // Duration
                    if !lead.engagementDuration.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "clock.fill")
                                .font(.system(size: 9))
                            Text(lead.engagementDuration)
                                .font(.caption2)
                                .fontWeight(.medium)
                        }
                        .foregroundStyle(.purple)
                    }

                    if let total = lead.estimateTotal, total > 0 {
                        Text("$\(total, specifier: "%.2f")")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.green)
                    }
                }
            }
            .padding(14)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isNew ? Color.blue.opacity(0.3) : Color.clear, lineWidth: isNew ? 1.5 : 0)
            )
        }
        .buttonStyle(.plain)
    }

    private var statusBadge: some View {
        Text(lead.status.rawValue)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(badgeColor)
            .clipShape(Capsule())
    }

    private var badgeColor: Color {
        switch lead.status {
        case .new: return .blue
        case .contacted: return .orange
        case .scheduled: return .purple
        case .estimated: return .teal
        case .won: return .green
        case .lost: return .red
        }
    }

    private var sourceIcon: String {
        switch lead.source {
        case .phone: return "phone.fill"
        case .referral: return "person.2.fill"
        case .walkIn: return "figure.walk"
        case .website: return "globe"
        case .manual: return "pencil"
        }
    }
}

// MARK: - Calendar Event Card

struct CalendarEventCard: View {
    let event: EKEvent
    var isAppEvent: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(cgColor: event.calendar.cgColor))
                .frame(width: 4)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(event.title ?? "Untitled")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .lineLimit(1)

                    if isAppEvent {
                        Image(systemName: "link")
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.orange)
                    }
                }

                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .font(.system(size: 10))
                    if event.isAllDay {
                        Text("All Day")
                            .font(.caption)
                    } else {
                        Text("\(event.startDate.formatted(date: .omitted, time: .shortened)) - \(event.endDate.formatted(date: .omitted, time: .shortened))")
                            .font(.caption)
                    }
                }
                .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(event.calendar.title)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                if !isAppEvent {
                    Text("External")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(.blue)
                }
            }
        }
        .padding(12)
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Entry Form (Lead or Job)

struct ScheduleEntryFormView: View {
    let title: String
    var existingLead: Lead?
    var prefilledDate: Date?
    var prefilledEntryType: EntryType = .lead
    let onSave: (Lead) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var entryType: EntryType = .lead
    @State private var name = ""
    @State private var phone = ""
    @State private var address = ""
    @State private var notes = ""
    @State private var status: LeadStatus = .new
    @State private var source: LeadSource = .manual
    @State private var fenceType = ""
    @State private var hasScheduledDate = false
    @State private var scheduledDate = Date()
    @State private var crewName = ""
    @State private var engagementDuration = ""
    @State private var linkedBidID: UUID?
    @State private var showDeleteConfirm = false
    @State private var showCreateProfile = false
    @State private var bidsStore = BidsStore.shared
    @State private var customerStore = CustomerStore.shared
    @State private var selectedCustomerID: UUID?
    @State private var showPartsPreview = false

    private let leadDurationOptions = ["1 Hour", "2 Hours", "Half Day", "Full Day"]
    private let jobDurationOptions = ["1 Hour", "2 Hours", "Half Day", "Full Day", "2 Days", "3 Days", "1 Week"]
    private var durationOptions: [String] { entryType == .lead ? leadDurationOptions : jobDurationOptions }

    // Linked bid for display
    private var linkedBid: SavedBid? {
        guard let id = linkedBidID else { return nil }
        return bidsStore.bids.first { $0.id == id }
    }

    init(title: String, existingLead: Lead? = nil, prefilledDate: Date? = nil,
         prefilledEntryType: EntryType = .lead, onSave: @escaping (Lead) -> Void) {
        self.title = title
        self.existingLead = existingLead
        self.prefilledDate = prefilledDate
        self.prefilledEntryType = prefilledEntryType
        self.onSave = onSave

        if let lead = existingLead {
            _entryType = State(initialValue: lead.entryType)
            _name = State(initialValue: lead.name)
            _phone = State(initialValue: lead.phone)
            _address = State(initialValue: lead.address)
            _notes = State(initialValue: lead.notes)
            _status = State(initialValue: lead.status)
            _source = State(initialValue: lead.source)
            _fenceType = State(initialValue: lead.fenceType)
            _hasScheduledDate = State(initialValue: lead.scheduledDate != nil)
            _scheduledDate = State(initialValue: lead.scheduledDate ?? Date())
            _crewName = State(initialValue: lead.crewName)
            _engagementDuration = State(initialValue: lead.engagementDuration)
            _linkedBidID = State(initialValue: lead.linkedBidID)
        } else {
            _entryType = State(initialValue: prefilledEntryType)
            if let date = prefilledDate {
                let cal = Calendar.current
                var comps = cal.dateComponents([.year, .month, .day], from: date)
                comps.hour = 9
                comps.minute = 0
                let defaultDate = cal.date(from: comps) ?? date
                _hasScheduledDate = State(initialValue: true)
                _scheduledDate = State(initialValue: defaultDate)
                _status = State(initialValue: .scheduled)
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                // Customer Info
                Section(entryType == .job ? "Customer & Job Info" : "Contact Info") {
                    // Customer profile picker
                    if !customerStore.customers.isEmpty {
                        Picker("From Customer Profile", selection: $selectedCustomerID) {
                            Text("Manual Entry").tag(UUID?.none)
                            ForEach(customerStore.customers) { customer in
                                Text(customer.name).tag(UUID?.some(customer.id))
                            }
                        }
                        .onChange(of: selectedCustomerID) { _, newID in
                            if let id = newID, let customer = customerStore.customer(for: id) {
                                name = customer.name
                                phone = customer.phone
                                address = customer.address
                            }
                        }
                    }

                    TextField(entryType == .job ? "Customer Name" : "Name", text: $name)
                    TextField("Phone", text: $phone)
                        .keyboardType(.phonePad)
                    TextField("Address", text: $address)
                }

                // Schedule
                Section("Schedule") {
                    Picker("Type", selection: $entryType) {
                        Text("Lead Contact").tag(EntryType.lead)
                        Text("Job").tag(EntryType.job)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: entryType) { _, newType in
                        // Reset multi-day duration if switching to lead
                        if newType == .lead && !leadDurationOptions.contains(engagementDuration) {
                            engagementDuration = ""
                        }
                    }

                    Toggle("Schedule Appointment", isOn: $hasScheduledDate)
                        .tint(Theme.orange)

                    if hasScheduledDate {
                        DatePicker("Date", selection: $scheduledDate, displayedComponents: .date)
                            .datePickerStyle(.compact)
                            .tint(Theme.orange)

                        DatePicker("Time", selection: $scheduledDate, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.compact)
                            .tint(Theme.orange)
                    }

                    Picker("Duration / Length of Gig", selection: $engagementDuration) {
                        Text("Not Set").tag("")
                        ForEach(durationOptions, id: \.self) { option in
                            Text(option).tag(option)
                        }
                    }
                }

                if entryType == .job {
                    Section("Crew Assignment") {
                        TextField("Crew Name / Foreman", text: $crewName)
                    }
                }

                // Linked Bid — attach crew parts list & diagram
                Section {
                    Picker("Attach Bid", selection: $linkedBidID) {
                        Text("None").tag(UUID?.none)
                        ForEach(bidsStore.bids) { bid in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(bid.customerName.isEmpty ? bid.fenceDescription : bid.customerName)
                                    Text("\(bid.fenceDescription) — \(bid.date.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tag(UUID?.some(bid.id))
                        }
                    }
                    .pickerStyle(.navigationLink)

                    if let bid = linkedBid {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.text.fill")
                                    .foregroundStyle(Theme.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(bid.fenceDescription)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                    Text("\(bid.itemsSummary.count) items")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    linkedBidID = nil
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                            }

                            // Auto-fill customer info from bid
                            if name.isEmpty && !bid.customerName.isEmpty {
                                Button {
                                    name = bid.customerName
                                    phone = bid.customerPhone
                                    address = bid.customerAddress
                                    fenceType = bid.category
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "arrow.up.doc.fill")
                                            .font(.caption)
                                        Text("Auto-fill customer info from bid")
                                            .font(.caption)
                                    }
                                    .foregroundStyle(Theme.orange)
                                }
                            }

                            Button {
                                showPartsPreview = true
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "list.bullet.rectangle")
                                        .font(.caption)
                                    Text("View Parts List (\(bid.itemsSummary.count) items)")
                                        .font(.caption)
                                        .fontWeight(.medium)
                                }
                                .foregroundStyle(.blue)
                            }
                        }

                        // Diagram preview
                        if let diagramImage = bid.diagramImage {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Image(systemName: "pencil.and.ruler.fill")
                                        .font(.caption)
                                        .foregroundStyle(.purple)
                                    Text("Diagram Attached")
                                        .font(.caption)
                                        .fontWeight(.medium)
                                        .foregroundStyle(.purple)
                                }
                                Image(uiImage: diagramImage)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(maxHeight: 150)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                } header: {
                    HStack(spacing: 6) {
                        Image(systemName: "paperclip")
                        Text("Attachment")
                    }
                }

                Section("Notes") {
                    TextField("Notes...", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }

                if CalendarSyncManager.shared.isAuthorized && hasScheduledDate {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Image(systemName: "calendar.badge.checkmark")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.green)
                                Text("Will sync to \(CalendarSyncManager.shared.selectedCalendar?.title ?? "Calendar")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if linkedBid != nil {
                                HStack(spacing: 8) {
                                    Image(systemName: "list.bullet.rectangle.portrait.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(.blue)
                                    Text("Material parts list will be included in calendar entry")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            HStack(spacing: 8) {
                                Image(systemName: "person.text.rectangle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.orange)
                                Text("Customer info (name, phone, address) included")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    Button {
                        saveEntry()
                    } label: {
                        HStack {
                            Spacer()
                            Text(existingLead != nil ? "Update" : "Schedule!")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Theme.orange)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                // Add Customer Profile button
                Section {
                    Button {
                        showCreateProfile = true
                    } label: {
                        HStack {
                            Spacer()
                            Image(systemName: "person.crop.circle.badge.plus")
                                .foregroundStyle(.white)
                            Text("Add Customer Profile")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Color.blue)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                if existingLead != nil {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            HStack {
                                Spacer()
                                Text("Delete")
                                    .fontWeight(.semibold)
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    KeyboardDismissIcon()
                }
            }
            .alert("Delete Entry?", isPresented: $showDeleteConfirm) {
                Button("Delete", role: .destructive) {
                    if let lead = existingLead {
                        LeadStore.shared.delete(lead)
                    }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This entry will be permanently removed.")
            }
            .sheet(isPresented: $showPartsPreview) {
                if let bid = linkedBid {
                    NavigationStack {
                        PartsListPreviewView(bid: bid)
                    }
                }
            }
            .sheet(isPresented: $showCreateProfile) {
                NavigationStack {
                    CreateCustomerFromLeadView(lead: buildLeadForProfile())
                }
            }
        }
    }

    private func buildLeadForProfile() -> Lead {
        Lead(
            name: name, phone: phone, address: address,
            notes: notes, status: status, source: source,
            fenceType: fenceType, scheduledDate: hasScheduledDate ? scheduledDate : nil,
            entryType: entryType, crewName: crewName,
            engagementDuration: engagementDuration
        )
    }

    private func saveEntry() {
        var lead: Lead
        if var existing = existingLead {
            existing.entryType = entryType
            existing.name = name
            existing.phone = phone
            existing.address = address
            existing.notes = notes
            existing.status = entryType == .job ? .scheduled : status
            existing.source = source
            existing.fenceType = fenceType
            existing.scheduledDate = hasScheduledDate ? scheduledDate : nil
            existing.crewName = crewName
            existing.engagementDuration = engagementDuration
            existing.linkedBidID = linkedBidID
            lead = existing
        } else {
            lead = Lead(
                name: name,
                phone: phone,
                address: address,
                notes: notes,
                status: entryType == .job ? .scheduled : (hasScheduledDate ? .scheduled : status),
                source: source,
                fenceType: fenceType,
                scheduledDate: hasScheduledDate ? scheduledDate : nil,
                entryType: entryType,
                crewName: crewName,
                engagementDuration: engagementDuration,
                linkedBidID: linkedBidID
            )
        }
        onSave(lead)
        dismiss()
    }
}

// MARK: - Parts List Preview

struct PartsListPreviewView: View {
    let bid: SavedBid
    @Environment(\.dismiss) private var dismiss
    @State private var checkedItems: Set<String> = []

    private var groupedItems: [(category: String, items: [SavedLineItem])] {
        let grouped = Dictionary(grouping: bid.itemsSummary) { $0.category.isEmpty ? "Materials" : $0.category }
        var seen = Set<String>()
        var result: [(String, [SavedLineItem])] = []
        for item in bid.itemsSummary {
            let cat = item.category.isEmpty ? "Materials" : item.category
            if seen.insert(cat).inserted {
                result.append((cat, grouped[cat] ?? []))
            }
        }
        return result
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "cart.fill")
                        .foregroundStyle(Theme.orange)
                        .font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bid.fenceDescription)
                            .font(.subheadline)
                            .fontWeight(.medium)
                        if !bid.customerName.isEmpty {
                            Text(bid.customerName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            ForEach(groupedItems, id: \.category) { group in
                Section(group.category) {
                    ForEach(Array(group.items.enumerated()), id: \.offset) { _, item in
                        Button {
                            if checkedItems.contains(item.name) {
                                checkedItems.remove(item.name)
                            } else {
                                checkedItems.insert(item.name)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: checkedItems.contains(item.name) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(checkedItems.contains(item.name) ? .green : .gray)
                                    .font(.title3)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                        .foregroundStyle(.primary)
                                        .strikethrough(checkedItems.contains(item.name))
                                    Text("\(item.quantity == item.quantity.rounded() ? "\(Int(item.quantity))" : String(format: "%.1f", item.quantity)) \(item.unit)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Text(item.quantity == item.quantity.rounded() ? "\(Int(item.quantity))" : String(format: "%.1f", item.quantity))
                                    .font(.title3)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(Theme.orange)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Section {
                HStack {
                    Text("Progress")
                        .font(.subheadline)
                    Spacer()
                    Text("\(checkedItems.count) / \(bid.itemsSummary.count)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: Double(checkedItems.count), total: Double(max(bid.itemsSummary.count, 1)))
                    .tint(.green)
            }

            if let diagramImage = bid.diagramImage {
                Section("Diagram") {
                    Image(uiImage: diagramImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .navigationTitle("Material Pickup List")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { dismiss() }
            }
        }
    }
}

// Keep LeadsView as a typealias for backward compatibility
typealias LeadsView = ScheduleView

#Preview {
    NavigationStack {
        ScheduleView()
    }
}
