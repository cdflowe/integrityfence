import SwiftUI

struct LeadDetailView: View {
    let lead: Lead
    @State private var leadStore = LeadStore.shared
    @State private var customerStore = CustomerStore.shared
    @State private var calendarSync = CalendarSyncManager.shared
    @State private var editingLead: Lead?

    private var currentLead: Lead {
        leadStore.leads.first(where: { $0.id == lead.id }) ?? lead
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: currentLead.entryType == .job ? "hammer.fill" : "person.fill")
                        .font(.title2)
                        .foregroundStyle(currentLead.entryType == .job ? .blue : Theme.orange)
                        .frame(width: 40, height: 40)
                        .background((currentLead.entryType == .job ? Color.blue : Theme.orange).opacity(0.12))
                        .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 4) {
                        Text(currentLead.name)
                            .font(.title3)
                            .fontWeight(.bold)
                        Text(currentLead.entryType == .job ? "Job" : "Lead")
                            .font(.caption)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(currentLead.entryType == .job ? .blue : Theme.orange)
                            .clipShape(Capsule())
                    }

                    Spacer()

                    statusBadge
                }
                .padding(.vertical, 4)
            }

            Section("Contact") {
                if !currentLead.phone.isEmpty {
                    DetailInfoRow(icon: "phone.fill", label: "Phone", value: currentLead.phone, color: .green)
                }
                if !currentLead.address.isEmpty {
                    DetailInfoRow(icon: "mappin.and.ellipse", label: "Address", value: currentLead.address, color: .red)
                }
                DetailInfoRow(icon: "envelope.fill", label: "Source", value: currentLead.source.rawValue, color: .blue)
            }

            Section("Details") {
                if !currentLead.fenceType.isEmpty {
                    DetailInfoRow(icon: "square.grid.3x3.topleft.filled", label: "Fence Type", value: currentLead.fenceType, color: Theme.orange)
                }
                if let total = currentLead.estimateTotal, total > 0 {
                    DetailInfoRow(icon: "dollarsign.circle.fill", label: "Estimate", value: String(format: "$%.2f", total), color: .green)
                }
                if currentLead.entryType == .job && !currentLead.crewName.isEmpty {
                    DetailInfoRow(icon: "person.3.fill", label: "Crew", value: currentLead.crewName, color: .purple)
                }
                if !currentLead.engagementDuration.isEmpty {
                    DetailInfoRow(icon: "clock.fill", label: "Duration", value: currentLead.engagementDuration, color: .indigo)
                }
            }

            Section("Schedule") {
                if let date = currentLead.scheduledDate {
                    DetailInfoRow(icon: "calendar", label: "Scheduled", value: date.formatted(date: .long, time: .shortened), color: .purple)
                } else {
                    DetailInfoRow(icon: "calendar", label: "Scheduled", value: "Not scheduled", color: .gray)
                }
                DetailInfoRow(icon: "clock.arrow.circlepath", label: "Created", value: currentLead.createdDate.formatted(date: .long, time: .shortened), color: .gray)
            }

            if !currentLead.notes.isEmpty {
                Section("Notes") {
                    Text(currentLead.notes)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if let profile = linkedProfile {
                Section("Customer Profile") {
                    NavigationLink {
                        CustomerDetailView(customer: profile)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "person.crop.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(profile.name)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                Text("View Profile")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(currentLead.entryType == .job ? "Job Details" : "Lead Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editingLead = currentLead
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "pencil")
                        Text("Edit")
                    }
                    .font(.subheadline)
                    .fontWeight(.semibold)
                }
            }
        }
        .sheet(item: $editingLead) { lead in
            ScheduleEntryFormView(title: "Edit \(lead.entryType == .job ? "Job" : "Lead")", existingLead: lead) { updated in
                leadStore.update(updated)
                if updated.scheduledDate != nil && calendarSync.isAuthorized {
                    calendarSync.syncLeadToCalendar(updated)
                }
            }
        }
    }

    private var statusBadge: some View {
        Text(currentLead.status.rawValue)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(statusColor)
            .clipShape(Capsule())
    }

    private var statusColor: Color {
        switch currentLead.status {
        case .new: return .blue
        case .contacted: return .orange
        case .scheduled: return .purple
        case .estimated: return .teal
        case .won: return .green
        case .lost: return .red
        }
    }

    private var linkedProfile: CustomerProfile? {
        customerStore.customers.first(where: { $0.linkedLeadIDs.contains(lead.id) }) ??
        customerStore.customers.first(where: { $0.name.localizedCaseInsensitiveCompare(lead.name) == .orderedSame })
    }
}

private struct DetailInfoRow: View {
    let icon: String
    let label: String
    let value: String
    var color: Color = .primary

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(color)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Text(value)
                    .font(.subheadline)
            }
        }
    }
}
