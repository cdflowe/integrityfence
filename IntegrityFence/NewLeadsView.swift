import SwiftUI
import MapKit

// MARK: - Lead Map Section

@Observable
@MainActor
class LeadGeocoder {
    static let shared = LeadGeocoder()
    var coordinates: [UUID: CLLocationCoordinate2D] = [:]
    private var pending: Set<UUID> = []
    private var geocodedAddresses: [UUID: String] = [:]
    private var queue: [(UUID, String)] = []
    private var isProcessing = false

    func geocode(lead: Lead) {
        guard !lead.address.isEmpty else { return }
        if let prev = geocodedAddresses[lead.id], prev == lead.address {
            return
        }
        guard !pending.contains(lead.id) else { return }
        pending.insert(lead.id)
        queue.append((lead.id, lead.address))
        processNext()
    }

    private func processNext() {
        guard !isProcessing, let (id, address) = queue.first else { return }
        queue.removeFirst()
        isProcessing = true
        Task {
            if let request = MKGeocodingRequest(addressString: address),
               let items = try? await request.mapItems,
               let coord = items.first?.location.coordinate {
                coordinates[id] = coord
                geocodedAddresses[id] = address
            }
            pending.remove(id)
            isProcessing = false
            processNext()
        }
    }
}

enum MapFilter: String, CaseIterable {
    case all = "All"
    case leads = "Leads"
    case jobs = "Jobs"
}

struct LeadAnnotation: Identifiable {
    let id: UUID
    let name: String
    let coordinate: CLLocationCoordinate2D
    let isJob: Bool
    let isScheduled: Bool
}

struct LeadMapSection: View {
    let leads: [Lead]
    @Binding var mapFilter: MapFilter
    var onSelectLead: (Lead) -> Void = { _ in }
    @State private var geocoder = LeadGeocoder.shared
    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var searchText = ""
    @State private var selectedPinID: UUID?
    @FocusState private var searchFocused: Bool

    private var filteredLeads: [Lead] {
        leads.filter { lead in
            guard lead.status != .lost, !lead.address.isEmpty else { return false }
            switch mapFilter {
            case .all: return true
            case .leads: return lead.entryType == .lead
            case .jobs: return lead.entryType == .job
            }
        }
    }

    private var annotations: [LeadAnnotation] {
        filteredLeads.compactMap { lead in
            guard let coord = geocoder.coordinates[lead.id] else { return nil }
            return LeadAnnotation(
                id: lead.id,
                name: lead.name,
                coordinate: coord,
                isJob: lead.entryType == .job,
                isScheduled: lead.scheduledDate != nil
            )
        }
    }

    var body: some View {
        Section {
            Picker("Filter", selection: $mapFilter) {
                ForEach(MapFilter.allCases, id: \.self) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
            .listRowSeparator(.hidden)

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Search area (e.g. Bradford, TN)", text: $searchText)
                        .font(.subheadline)
                        .focused($searchFocused)
                        .submitLabel(.search)
                        .onSubmit { flyToSearch() }
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                            position = .userLocation(fallback: .automatic)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 8))

                if searchFocused {
                    Button("Cancel") {
                        searchFocused = false
                    }
                    .font(.subheadline)
                }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .listRowSeparator(.hidden)

            Map(position: $position, selection: $selectedPinID) {
                UserAnnotation()
                ForEach(annotations) { pin in
                    Marker(pin.name,
                           systemImage: pin.isJob ? "hammer.fill" : (pin.isScheduled ? "calendar" : "mappin"),
                           coordinate: pin.coordinate)
                        .tint(pin.isJob ? .blue : (pin.isScheduled ? .purple : Theme.orange))
                        .tag(pin.id)
                }
            }
            .mapControls {
                MapUserLocationButton()
                MapCompass()
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
            .onChange(of: selectedPinID) { _, newID in
                guard let id = newID,
                      let lead = leads.first(where: { $0.id == id }) else { return }
                selectedPinID = nil
                onSelectLead(lead)
            }
        } header: {
            HStack(spacing: 6) {
                Image(systemName: "map.fill")
                    .foregroundStyle(Theme.orange)
                Text("Map")
                if !annotations.isEmpty {
                    Spacer()
                    Text("\(annotations.count) pinned")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .onAppear {
            geocodeAll()
        }
        .onChange(of: leads.count) {
            geocodeAll()
        }
        .onChange(of: leads.map { "\($0.id)-\($0.address)" }) {
            geocodeAll()
        }
    }

    private func geocodeAll() {
        for lead in leads where lead.status != .lost && !lead.address.isEmpty {
            geocoder.geocode(lead: lead)
        }
    }

    private func flyToSearch() {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        searchFocused = false
        Task {
            if let request = MKGeocodingRequest(addressString: query),
               let items = try? await request.mapItems,
               let coord = items.first?.location.coordinate {
                withAnimation {
                    position = .region(MKCoordinateRegion(
                        center: coord,
                        latitudinalMeters: 25000,
                        longitudinalMeters: 25000
                    ))
                }
            }
        }
    }
}

struct NewLeadsView: View {
    @State private var leadStore = LeadStore.shared
    @State private var bidsStore = BidsStore.shared
    @State private var customerStore = CustomerStore.shared
    @State private var metaSettings = MetaMessengerSettings.shared
    @State private var calendarSync = CalendarSyncManager.shared
    @State private var showCreateProfile = false
    @State private var selectedLead: Lead?
    @State private var editingLead: Lead?
    @State private var showAddLead = false
    @State private var mapFilter: MapFilter = .all
    @State private var selectedBid: SavedBid?
    @State private var jobTimeFilter: JobTimeFilter = .today

    enum JobTimeFilter: String, CaseIterable {
        case today = "Today"
        case thisWeek = "This Week"
    }

    private var newMetaLeads: [Lead] {
        leadStore.leads.filter { $0.source == .metaMessenger && $0.status == .new }
    }

    private var allNewLeads: [Lead] {
        leadStore.leads.filter { $0.status == .new }
    }

    private var overdueLeads: [Lead] {
        leadStore.overdueLeads
    }

    private var jobEntries: [Lead] {
        leadStore.leads.filter { $0.entryType == .job && $0.status != .lost && !$0.address.isEmpty }
    }

    var body: some View {
        List {
            // Map with filter
            LeadMapSection(leads: leadStore.leads, mapFilter: $mapFilter) { lead in
                if lead.entryType == .job {
                    if let bidID = lead.linkedBidID,
                       let bid = bidsStore.bids.first(where: { $0.id == bidID }) {
                        selectedBid = bid
                    } else {
                        editingLead = lead
                    }
                } else {
                    editingLead = lead
                }
            }

            if mapFilter == .jobs || mapFilter == .all {
                // Jobs list
                let allJobs = mapFilter == .all ? jobEntries : leadStore.leads.filter { $0.entryType == .job && $0.status != .lost }
                let jobs = filteredJobs(from: allJobs)
                Section {
                    if jobs.isEmpty {
                        Text(jobTimeFilter == .today ? "No jobs scheduled today" : "No jobs scheduled this week")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    } else {
                        ForEach(jobs) { job in
                            JobListRow(
                                job: job,
                                bid: job.linkedBidID.flatMap { id in bidsStore.bids.first { $0.id == id } },
                                onMap: {
                                    openAddressInMaps(job.address)
                                },
                                onEdit: {
                                    editingLead = job
                                },
                                onTap: {
                                    if let bidID = job.linkedBidID,
                                       let bid = bidsStore.bids.first(where: { $0.id == bidID }) {
                                        selectedBid = bid
                                    } else {
                                        editingLead = job
                                    }
                                }
                            )
                        }
                    }
                } header: {
                    HStack(spacing: 6) {
                        Image(systemName: "hammer.fill")
                            .foregroundStyle(.blue)
                        Text("Jobs")
                        Spacer()
                        Picker("", selection: $jobTimeFilter) {
                            ForEach(JobTimeFilter.allCases, id: \.self) { filter in
                                Text(filter.rawValue).tag(filter)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 180)
                        Text("\(jobs.count)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            if mapFilter == .leads || mapFilter == .all {
                // Overdue alert banner
                if !overdueLeads.isEmpty {
                    Section {
                        VStack(spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.title3)
                                    .foregroundStyle(.red)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(overdueLeads.count) Lead\(overdueLeads.count == 1 ? "" : "s") Overdue")
                                        .font(.subheadline)
                                        .fontWeight(.bold)
                                        .foregroundStyle(.red)
                                    Text("Exceeded \(formattedSLA) response time — estimate needed")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                // Meta Messenger section
                if metaSettings.isConnected {
                    Section {
                        if newMetaLeads.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 36))
                                    .foregroundStyle(.green)
                                Text("No new Messenger leads")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                        } else {
                            ForEach(newMetaLeads) { lead in
                                NewLeadRow(lead: lead, onTap: {
                                    editingLead = lead
                                }, onCreateProfile: {
                                    selectedLead = lead
                                    showCreateProfile = true
                                })
                            }
                        }
                    } header: {
                        HStack(spacing: 8) {
                            Image(systemName: "message.fill")
                                .foregroundStyle(.blue)
                            Text("Meta Messenger")
                            Spacer()
                            if let date = metaSettings.lastSyncDate {
                                Text("Synced \(date.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                } else {
                    Section {
                        VStack(spacing: 16) {
                            Image(systemName: "bubble.left.and.bubble.right.fill")
                                .font(.system(size: 40))
                                .foregroundStyle(.tertiary)
                            Text("Meta Messenger not connected")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text("Connect in Settings to see incoming messages here")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } header: {
                        HStack(spacing: 8) {
                            Image(systemName: "message.fill")
                                .foregroundStyle(.blue)
                            Text("Meta Messenger")
                        }
                    }
                }

                // All other new leads
                let otherNewLeads = allNewLeads.filter { $0.source != .metaMessenger }
                if !otherNewLeads.isEmpty {
                    Section("Other New Leads") {
                        ForEach(otherNewLeads) { lead in
                            NewLeadRow(lead: lead, onTap: {
                                editingLead = lead
                            }, onCreateProfile: {
                                selectedLead = lead
                                showCreateProfile = true
                            })
                        }
                    }
                }
            }
        }
        .navigationTitle("Leads & Jobs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddLead = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showAddLead) {
            ScheduleEntryFormView(title: "New Lead", prefilledEntryType: .lead) { newLead in
                leadStore.add(newLead)
                if newLead.scheduledDate != nil && calendarSync.isAuthorized {
                    calendarSync.syncLeadToCalendar(newLead)
                }
            }
        }
        .sheet(isPresented: $showCreateProfile) {
            if let lead = selectedLead {
                NavigationStack {
                    CreateCustomerFromLeadView(lead: lead)
                }
            }
        }
        .sheet(item: $editingLead) { lead in
            ScheduleEntryFormView(title: "Edit Lead", existingLead: lead) { updated in
                leadStore.update(updated)
                if updated.scheduledDate != nil && calendarSync.isAuthorized {
                    calendarSync.syncLeadToCalendar(updated)
                }
            }
        }
        .navigationDestination(item: $selectedBid) { bid in
            if bid.status == .working {
                EstimateResultView(bid: bid)
            } else {
                BidDetailView(bid: bid)
            }
        }
    }

    private func filteredJobs(from jobs: [Lead]) -> [Lead] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        switch jobTimeFilter {
        case .today:
            return jobs.filter { job in
                guard let date = job.scheduledDate else { return false }
                return cal.isDate(date, inSameDayAs: today)
            }
        case .thisWeek:
            guard let weekStart = cal.dateInterval(of: .weekOfYear, for: today)?.start,
                  let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) else { return jobs }
            return jobs.filter { job in
                guard let date = job.scheduledDate else { return false }
                return date >= weekStart && date < weekEnd
            }
        }
    }

    private var formattedSLA: String {
        let hours = AppSettings.shared.leadResponseTimeHours
        if hours < 1 { return "\(Int(hours * 60))min" }
        if hours == 1 { return "1 hour" }
        if hours < 24 { return "\(Int(hours)) hour" }
        if hours == 24 { return "24 hour" }
        let days = Int(hours / 24)
        return "\(days) day"
    }
}

// MARK: - Job List Row

struct JobListRow: View {
    let job: Lead
    let bid: SavedBid?
    var onMap: () -> Void = {}
    var onEdit: () -> Void = {}
    var onTap: () -> Void = {}

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "hammer.fill")
                .font(.title3)
                .foregroundStyle(.blue)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 3) {
                Text(job.name)
                    .font(.subheadline)
                    .fontWeight(.semibold)

                if !job.address.isEmpty {
                    Text(job.address)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    if let bid = bid {
                        Text(bid.status.rawValue)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(statusColor(bid.status))
                            .clipShape(Capsule())

                        Text("$\(bid.grandTotal, specifier: "%.0f")")
                            .font(.caption)
                            .fontWeight(.medium)
                    }

                    if let date = job.scheduledDate {
                        Text(date.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Spacer()

            if !job.address.isEmpty {
                Button {
                    onMap()
                } label: {
                    Image(systemName: "map.fill")
                        .font(.subheadline)
                        .foregroundStyle(.blue)
                        .frame(width: 32, height: 32)
                        .background(.blue.opacity(0.12))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }

            Button {
                onEdit()
            } label: {
                Image(systemName: "pencil")
                    .font(.subheadline)
                    .foregroundStyle(Theme.orange)
                    .frame(width: 32, height: 32)
                    .background(Theme.orange.opacity(0.12))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
    }

    private func statusColor(_ status: BidStatus) -> Color {
        switch status {
        case .working: return .gray
        case .out: return .blue
        case .accepted: return .green
        case .lost: return .red
        case .completed: return .purple
        }
    }
}

// MARK: - New Lead Row

struct NewLeadRow: View {
    let lead: Lead
    var onTap: () -> Void = {}
    var onCreateProfile: () -> Void = {}

    @State private var customerStore = CustomerStore.shared

    private var hasProfile: Bool {
        customerStore.customers.contains { $0.linkedLeadIDs.contains(lead.id) }
    }

    private var isOverdue: Bool {
        LeadStore.isOverdue(lead)
    }

    private var elapsed: String {
        LeadStore.timeElapsed(since: lead.createdDate)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                // Icon with overdue indicator
                ZStack(alignment: .topTrailing) {
                    Image(systemName: lead.source == .metaMessenger ? "message.fill" : lead.source.icon)
                        .font(.title3)
                        .foregroundStyle(isOverdue ? .red : (lead.source == .metaMessenger ? .blue : Theme.orange))
                        .frame(width: 32)
                    if isOverdue {
                        Circle()
                            .fill(.red)
                            .frame(width: 10, height: 10)
                            .overlay(
                                Circle().stroke(.white, lineWidth: 1.5)
                            )
                            .offset(x: 4, y: -4)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(lead.name)
                            .font(.subheadline)
                            .fontWeight(.semibold)

                        // Time elapsed badge
                        HStack(spacing: 3) {
                            Image(systemName: "clock.fill")
                                .font(.system(size: 8))
                            Text(elapsed)
                                .font(.system(size: 9, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(isOverdue ? .red : .gray)
                        .clipShape(Capsule())
                    }

                    if !lead.phone.isEmpty {
                        Text(lead.phone)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 6) {
                        Text(lead.createdDate.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)

                        if isOverdue {
                            Text("OVERDUE")
                                .font(.system(size: 8, weight: .heavy))
                                .foregroundStyle(.red)
                        }
                    }
                }

                Spacer()

                if !lead.address.isEmpty {
                    Button {
                        openAddressInMaps(lead.address)
                    } label: {
                        Image(systemName: "map.fill")
                            .font(.subheadline)
                            .foregroundStyle(.blue)
                            .frame(width: 32, height: 32)
                            .background(.blue.opacity(0.12))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    onTap()
                } label: {
                    Image(systemName: "pencil")
                        .font(.subheadline)
                        .foregroundStyle(Theme.orange)
                        .frame(width: 32, height: 32)
                        .background(Theme.orange.opacity(0.12))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                if hasProfile {
                    Image(systemName: "person.crop.circle.badge.checkmark")
                        .foregroundStyle(.green)
                        .font(.title3)
                }
            }

            if !lead.notes.isEmpty {
                Text(lead.notes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.leading, 44)
            }

            if !lead.address.isEmpty {
                Text(lead.address)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, 44)
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(isOverdue ? Color.red.opacity(0.05) : nil)
    }
}

// MARK: - Create Customer from Lead

struct CreateCustomerFromLeadView: View {
    let lead: Lead
    @Environment(\.dismiss) private var dismiss
    @State private var customerStore = CustomerStore.shared

    @State private var name: String
    @State private var phone: String
    @State private var email: String = ""
    @State private var address: String
    @State private var notes: String

    init(lead: Lead) {
        self.lead = lead
        _name = State(initialValue: lead.name)
        _phone = State(initialValue: lead.phone)
        _address = State(initialValue: lead.address)
        _notes = State(initialValue: lead.notes)
    }

    var body: some View {
        Form {
            Section("Contact Information") {
                TextField("Name", text: $name)
                TextField("Phone", text: $phone)
                    .keyboardType(.phonePad)
                TextField("Email", text: $email)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                TextField("Address", text: $address)
            }

            Section("Notes") {
                TextEditor(text: $notes)
                    .frame(minHeight: 80)
            }

            Section {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.blue)
                    Text("This profile will be linked to the lead from \(lead.source.rawValue)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("New Customer Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") {
                    saveProfile()
                }
                .fontWeight(.semibold)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            name = lead.name
            phone = lead.phone
            address = lead.address
            notes = lead.notes
        }
    }

    private func saveProfile() {
        let profile = CustomerProfile(
            name: name.trimmingCharacters(in: .whitespaces),
            phone: phone,
            email: email,
            address: address,
            notes: notes,
            linkedLeadIDs: [lead.id],
            source: lead.source.rawValue
        )
        customerStore.add(profile)
        dismiss()
    }
}

// MARK: - LeadSource icon helper

extension LeadSource {
    var icon: String {
        switch self {
        case .metaMessenger: return "message.fill"
        case .phone: return "phone.fill"
        case .referral: return "person.2.fill"
        case .walkIn: return "figure.walk"
        case .website: return "globe"
        case .manual: return "square.and.pencil"
        }
    }
}

#Preview {
    NavigationStack {
        NewLeadsView()
    }
}
