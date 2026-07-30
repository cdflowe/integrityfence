import SwiftUI

// MARK: - Jobs View (Current & Next Week)

struct JobsView: View {
    @State private var leadStore = LeadStore.shared
    @State private var bidsStore = BidsStore.shared
    @State private var selectedJob: Lead?
    @State private var selectedTab: JobTab = .thisWeek

    enum JobTab: String, CaseIterable {
        case thisWeek = "This Week"
        case nextWeek = "Next Week"
    }

    private var thisWeekJobs: [Lead] {
        jobsForWeekOffset(0)
    }

    private var nextWeekJobs: [Lead] {
        jobsForWeekOffset(1)
    }

    private var displayedJobs: [Lead] {
        selectedTab == .thisWeek ? thisWeekJobs : nextWeekJobs
    }

    private func jobsForWeekOffset(_ offset: Int) -> [Lead] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let weekStart = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today)),
              let targetStart = cal.date(byAdding: .weekOfYear, value: offset, to: weekStart),
              let targetEnd = cal.date(byAdding: .weekOfYear, value: 1, to: targetStart)
        else { return [] }

        return leadStore.leads.filter { lead in
            guard let scheduled = lead.scheduledDate else { return false }
            guard lead.status == .scheduled || lead.status == .won || lead.status == .estimated else { return false }
            let days = LeadStore.durationDays(for: lead)
            let startDay = cal.startOfDay(for: scheduled)
            let endDay = cal.date(byAdding: .day, value: max(days, 1), to: startDay) ?? startDay.addingTimeInterval(86400)
            // Job overlaps with this week if it starts before week ends and ends after week starts
            return startDay < targetEnd && endDay > targetStart
        }.sorted { ($0.scheduledDate ?? .distantPast) < ($1.scheduledDate ?? .distantPast) }
    }

    /// Find the linked bid for a job — uses linkedBidID first, falls back to name match
    private func matchingBid(for lead: Lead) -> SavedBid? {
        if let bidID = lead.linkedBidID {
            return bidsStore.bids.first { $0.id == bidID }
        }
        // Fallback: match by customer name
        let name = lead.name.trimmingCharacters(in: .whitespaces).lowercased()
        guard !name.isEmpty else { return nil }
        return bidsStore.bids.first { $0.customerName.trimmingCharacters(in: .whitespaces).lowercased() == name }
            ?? bidsStore.bids.first { $0.customerName.lowercased().contains(name) || name.contains($0.customerName.lowercased()) }
    }

    private func weekDateRange(_ offset: Int) -> String {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let weekStart = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today)),
              let targetStart = cal.date(byAdding: .weekOfYear, value: offset, to: weekStart),
              let targetEnd = cal.date(byAdding: .day, value: 6, to: targetStart)
        else { return "" }
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d"
        return "\(fmt.string(from: targetStart)) - \(fmt.string(from: targetEnd))"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Tab picker
            HStack(spacing: 0) {
                ForEach(JobTab.allCases, id: \.self) { tab in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { selectedTab = tab }
                    } label: {
                        VStack(spacing: 6) {
                            HStack(spacing: 6) {
                                Text(tab.rawValue)
                                    .font(.subheadline)
                                    .fontWeight(selectedTab == tab ? .bold : .medium)
                                let count = tab == .thisWeek ? thisWeekJobs.count : nextWeekJobs.count
                                if count > 0 {
                                    Text("\(count)")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 20, height: 20)
                                        .background(Theme.orange)
                                        .clipShape(Circle())
                                }
                            }
                            .foregroundStyle(selectedTab == tab ? Theme.orange : .secondary)

                            Rectangle()
                                .fill(selectedTab == tab ? Theme.orange : Color.clear)
                                .frame(height: 2)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)

            // Date range subtitle
            Text(selectedTab == .thisWeek ? weekDateRange(0) : weekDateRange(1))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 4)

            if displayedJobs.isEmpty {
                Spacer()
                VStack(spacing: 16) {
                    Image(systemName: "hammer.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.tertiary)
                    Text("No jobs scheduled")
                        .foregroundStyle(.secondary)
                    Text("Jobs appear here when jobs are scheduled in the Schedule tab")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(displayedJobs) { job in
                            JobCard(job: job, bid: matchingBid(for: job)) {
                                selectedJob = job
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
            }
        }
        .background(Theme.background)
        .navigationTitle("Jobs")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selectedJob) { job in
            JobDetailView(job: job, bid: matchingBid(for: job))
        }
    }
}

// MARK: - Job Card

struct JobCard: View {
    let job: Lead
    let bid: SavedBid?
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 10) {
                // Header
                HStack {
                    Image(systemName: job.entryType == .job ? "person.3.fill" : "person.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(job.entryType == .job ? .green : .blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(job.name)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary)
                        if let date = job.scheduledDate {
                            HStack(spacing: 4) {
                                Image(systemName: "calendar")
                                    .font(.system(size: 10))
                                Text(date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                let days = LeadStore.durationDays(for: job)
                                if days > 1 {
                                    Text("(\(days) days)")
                                        .font(.caption)
                                        .fontWeight(.medium)
                                        .foregroundStyle(Theme.orange)
                                }
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()

                    // Status badge
                    Text(job.status.rawValue)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(statusColor(job.status))
                        .clipShape(Capsule())
                }

                // Contact row
                HStack(spacing: 16) {
                    if !job.phone.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "phone.fill")
                                .font(.system(size: 10))
                            Text(job.phone)
                                .font(.caption)
                        }
                        .foregroundStyle(.blue)
                    }
                    if !job.address.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "map.fill")
                                .font(.system(size: 10))
                            Text(job.address)
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .foregroundStyle(.blue)
                    }
                    Spacer()
                    if bid != nil {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.text.fill")
                                .font(.system(size: 10))
                            Text("Bid")
                                .font(.caption)
                                .fontWeight(.medium)
                        }
                        .foregroundStyle(.green)
                    }
                }

                // Bottom row
                HStack(spacing: 12) {
                    if !job.crewName.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "person.3.sequence.fill")
                                .font(.system(size: 10))
                            Text(job.crewName)
                                .font(.caption)
                        }
                        .foregroundStyle(.green)
                    }
                    if !job.fenceType.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "square.grid.3x3.fill")
                                .font(.system(size: 10))
                            Text(job.fenceType)
                                .font(.caption)
                        }
                        .foregroundStyle(.teal)
                    }
                    if !job.engagementDuration.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "clock.fill")
                                .font(.system(size: 10))
                            Text(job.engagementDuration)
                                .font(.caption)
                        }
                        .foregroundStyle(.purple)
                    }
                }
            }
            .padding(14)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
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
}

// MARK: - Job Detail View

struct JobDetailView: View {
    let job: Lead
    let bid: SavedBid?
    @State private var showMaterialList = false
    @State private var showBidDetail = false

    var body: some View {
        List {
            // Contact Info
            Section("Contact Information") {
                LabeledRow(label: "Name", value: job.name)
                if !job.phone.isEmpty {
                    HStack {
                        Text("Phone")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Link(destination: URL(string: "tel:\(job.phone.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "(", with: "").replacingOccurrences(of: ")", with: "").replacingOccurrences(of: "-", with: ""))")!) {
                            HStack(spacing: 4) {
                                Image(systemName: "phone.fill")
                                    .font(.system(size: 12))
                                Text(job.phone)
                                    .font(.subheadline)
                            }
                            .foregroundStyle(.blue)
                        }
                    }
                }
                if !job.address.isEmpty {
                    HStack {
                        Text("Address")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            openAddressInMaps(job.address)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "map.fill")
                                    .font(.system(size: 12))
                                Text(job.address)
                                    .font(.subheadline)
                                    .multilineTextAlignment(.trailing)
                            }
                            .foregroundStyle(.blue)
                        }
                    }
                }
            }

            // Job Details
            Section("Job Details") {
                if let date = job.scheduledDate {
                    LabeledRow(label: "Scheduled", value: date.formatted(date: .long, time: .shortened))
                }
                let days = LeadStore.durationDays(for: job)
                if days > 1 {
                    LabeledRow(label: "Duration", value: job.engagementDuration)
                    if let start = job.scheduledDate {
                        let end = Calendar.current.date(byAdding: .day, value: days - 1, to: start) ?? start
                        LabeledRow(label: "End Date", value: end.formatted(date: .long, time: .omitted))
                    }
                } else if !job.engagementDuration.isEmpty {
                    LabeledRow(label: "Duration", value: job.engagementDuration)
                }
                if !job.fenceType.isEmpty {
                    LabeledRow(label: "Fence Type", value: job.fenceType)
                }
                if !job.crewName.isEmpty {
                    LabeledRow(label: "Crew", value: job.crewName)
                }
                LabeledRow(label: "Status", value: job.status.rawValue)
            }

            // Saved Bid Link
            if let bid = bid {
                Section("Estimate") {
                    Button {
                        showBidDetail = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "doc.text.fill")
                                .font(.title3)
                                .foregroundStyle(Theme.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("View Saved Bid")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.primary)
                                Text(bid.fenceDescription)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("Saved \(bid.date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                // Material Pickup List (no prices)
                Section("Material Pickup List") {
                    ForEach(bid.itemsSummary, id: \.name) { item in
                        HStack {
                            Text(item.name)
                                .font(.subheadline)
                            Spacer()
                            Text("Qty: \(formattedQty(item.quantity))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        showMaterialList = true
                    } label: {
                        HStack {
                            Spacer()
                            Image(systemName: "square.and.arrow.up")
                            Text("Share Pickup List")
                                .fontWeight(.medium)
                            Spacer()
                        }
                    }
                    .tint(Theme.orange)
                }
            } else {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 28))
                            .foregroundStyle(.tertiary)
                        Text("No matching bid found")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("Save a bid with this customer's name to link it here")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
            }

            // Notes
            if !job.notes.isEmpty {
                Section("Notes") {
                    Text(job.notes)
                        .font(.subheadline)
                }
            }
        }
        .navigationTitle(job.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showMaterialList) {
            if let bid = bid {
                ShareSheet(items: [buildPickupListText(bid)])
            }
        }
        .navigationDestination(isPresented: $showBidDetail) {
            if let bid = bid {
                BidDetailView(bid: bid)
            }
        }
    }

    private func formattedQty(_ qty: Double) -> String {
        qty == qty.rounded() ? String(format: "%.0f", qty) : String(format: "%.1f", qty)
    }

    private func buildPickupListText(_ bid: SavedBid) -> String {
        var text = "MATERIAL PICKUP LIST\n"
        text += "Customer: \(bid.customerName)\n"
        text += "Fence: \(bid.fenceDescription)\n"
        text += "Date: \(Date().formatted(date: .long, time: .omitted))\n"
        text += String(repeating: "-", count: 40) + "\n\n"

        for item in bid.itemsSummary {
            text += "\u{2610} \(item.name) \u{2014} Qty: \(formattedQty(item.quantity))\n"
        }

        text += "\n" + String(repeating: "-", count: 40)
        text += "\n\nGenerated by \(CompanyInfo.name)"
        return text
    }
}

// MARK: - Navigation Destination extension for optional binding
extension View {
    func navigationDestination<V: Hashable & Identifiable, D: View>(item: Binding<V?>, @ViewBuilder destination: @escaping (V) -> D) -> some View {
        self.navigationDestination(isPresented: Binding(
            get: { item.wrappedValue != nil },
            set: { if !$0 { item.wrappedValue = nil } }
        )) {
            if let value = item.wrappedValue {
                destination(value)
            }
        }
    }
}

#Preview {
    NavigationStack {
        JobsView()
    }
}
