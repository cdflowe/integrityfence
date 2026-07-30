import SwiftUI
import MessageUI
import ContactsUI

// MARK: - Messages View

struct MessagesView: View {
    @State private var leadStore = LeadStore.shared
    @State private var bidsStore = BidsStore.shared
    @State private var msgSettings = MessagingSettings.shared
    @State private var filterTab: MessageFilter = .all
    @State private var searchText = ""
    @State private var selectedContact: Lead?
    @State private var showCompose = false
    @State private var composeRecipient = ""
    @State private var composeEntryType: EntryType = .lead
    @State private var composeBody = ""
    @State private var showDeleteConfirm = false
    @State private var contactToDelete: Lead?
    @State private var showNewMessage = false

    enum MessageFilter: String, CaseIterable {
        case all = "All"
        case lead = "Leads"
        case job = "Jobs"

        var entryType: EntryType? {
            switch self {
            case .all: return nil
            case .lead: return .lead
            case .job: return .job
            }
        }
    }

    private var filteredContacts: [Lead] {
        var contacts = leadStore.leads.filter { !$0.phone.isEmpty }

        if let type = filterTab.entryType {
            contacts = contacts.filter { $0.entryType == type }
        }

        if !searchText.isEmpty {
            contacts = contacts.filter {
                $0.name.localizedCaseInsensitiveContains(searchText) ||
                $0.phone.localizedCaseInsensitiveContains(searchText) ||
                $0.crewName.localizedCaseInsensitiveContains(searchText)
            }
        }

        return contacts.sorted { $0.name < $1.name }
    }

    private var leadContacts: [Lead] {
        leadStore.leads.filter { !$0.phone.isEmpty && $0.entryType == .lead }
    }

    private var jobContacts: [Lead] {
        leadStore.leads.filter { !$0.phone.isEmpty && $0.entryType == .job }
    }

    var body: some View {
        VStack(spacing: 0) {
            // New Message button
            Button {
                showNewMessage = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 14, weight: .semibold))
                    Text("New Message")
                        .fontWeight(.semibold)
                    Spacer()
                }
                .font(.subheadline)
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Theme.orange)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .padding(.horizontal)
            .padding(.top, 10)
            .padding(.bottom, 4)

            // Filter tabs
            filterBar
                .padding(.top, 4)

            // Search bar
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search contacts...", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(10)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal)
            .padding(.vertical, 8)

            if filteredContacts.isEmpty {
                Spacer()
                VStack(spacing: 16) {
                    Image(systemName: "message.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.tertiary)
                    Text("No contacts with phone numbers")
                        .foregroundStyle(.secondary)
                    Text("Add a phone number to your leads or jobs in the Schedule tab")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                Spacer()
            } else {
                List {
                    ForEach(filteredContacts) { contact in
                        MessageContactRow(contact: contact) {
                            sendMessage(to: contact.phone, name: contact.name, entryType: contact.entryType, lead: contact)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                contactToDelete = contact
                                showDeleteConfirm = true
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button {
                                sendMessage(to: contact.phone, name: contact.name, entryType: contact.entryType, lead: contact)
                            } label: {
                                Label("Reply", systemImage: "arrowshape.turn.up.left.fill")
                            }
                            .tint(.blue)
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .background(Theme.background)
        .navigationTitle("Messages")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showCompose) {
            if MFMessageComposeViewController.canSendText() {
                SMSComposeView(
                    recipient: composeRecipient,
                    entryType: composeEntryType,
                    contactName: selectedContact?.name ?? "",
                    body: composeBody
                )
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.orange)
                    Text("SMS Not Available")
                        .font(.headline)
                    Text("This device cannot send text messages. Please use a device with cellular capabilities.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Button("OK") { showCompose = false }
                        .buttonStyle(.bordered)
                }
                .presentationDetents([.medium])
            }
        }
        .sheet(isPresented: $showNewMessage) {
            NewMessageSheet { phone, name in
                sendMessage(to: phone, name: name, entryType: .lead, lead: nil)
            }
        }
        .alert("Delete Contact?", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) {
                if let contact = contactToDelete {
                    leadStore.delete(contact)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will remove \(contactToDelete?.name ?? "this contact") from your schedule.")
        }
    }

    // MARK: - Send Message

    private func sendMessage(to phone: String, name: String, entryType: EntryType, lead: Lead?) {
        let msgSettings = MessagingSettings.shared

        // Build body from template if we have a lead
        let body: String
        if let lead = lead {
            body = msgSettings.buildMessage(for: lead)
        } else {
            body = ""
        }

        selectedContact = lead
        composeRecipient = phone
        composeEntryType = entryType
        composeBody = body
        showCompose = true
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        HStack(spacing: 0) {
            ForEach(MessageFilter.allCases, id: \.self) { filter in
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

                            let count = contactCountFor(filter)
                            if count > 0 {
                                Text("\(count)")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 18, height: 18)
                                    .background(colorFor(filter))
                                    .clipShape(Circle())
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

    private func iconFor(_ filter: MessageFilter) -> String {
        switch filter {
        case .all: return "message.fill"
        case .lead: return "person.fill"
        case .job: return "hammer.fill"
        }
    }

    private func colorFor(_ filter: MessageFilter) -> Color {
        switch filter {
        case .all: return Theme.orange
        case .lead: return .blue
        case .job: return .green
        }
    }

    private func contactCountFor(_ filter: MessageFilter) -> Int {
        switch filter {
        case .all: return leadStore.leads.filter { !$0.phone.isEmpty }.count
        case .lead: return leadContacts.count
        case .job: return jobContacts.count
        }
    }
}

// MARK: - New Message Sheet

struct NewMessageSheet: View {
    let onSend: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var leadStore = LeadStore.shared
    @State private var bidsStore = BidsStore.shared
    @State private var msgSettings = MessagingSettings.shared
    @State private var searchText = ""
    @State private var manualNumber = ""
    @State private var showContactPicker = false

    private struct RecipientOption: Identifiable {
        let id = UUID()
        let name: String
        let phone: String
        let source: String  // "Lead", "Job", "Bid"
        let sourceColor: Color
    }

    private var recipientOptions: [RecipientOption] {
        var options: [RecipientOption] = []

        // Leads with phone numbers
        for lead in leadStore.leads where !lead.phone.isEmpty && lead.entryType == .lead {
            options.append(RecipientOption(name: lead.name, phone: lead.phone, source: "Lead", sourceColor: .blue))
        }

        // Jobs with phone numbers
        for lead in leadStore.leads where !lead.phone.isEmpty && lead.entryType == .job {
            options.append(RecipientOption(name: lead.name, phone: lead.phone, source: "Job", sourceColor: .green))
        }

        // Bid customers — only add if they don't already exist from leads/jobs
        let existingPhones = Set(options.map { normalizePhone($0.phone) })
        let _ = Set(options.map { $0.name.lowercased() })
        for bid in bidsStore.bids where !bid.customerName.isEmpty {
            // Try to find a matching lead by name to get the phone
            if let matchingLead = leadStore.leads.first(where: {
                $0.name.localizedCaseInsensitiveContains(bid.customerName) && !$0.phone.isEmpty
            }) {
                let normalizedPhone = normalizePhone(matchingLead.phone)
                if !existingPhones.contains(normalizedPhone) {
                    options.append(RecipientOption(
                        name: bid.customerName,
                        phone: matchingLead.phone,
                        source: "Bid",
                        sourceColor: Theme.orange
                    ))
                }
            }
        }

        // Filter by search
        if !searchText.isEmpty {
            return options.filter {
                $0.name.localizedCaseInsensitiveContains(searchText) ||
                $0.phone.localizedCaseInsensitiveContains(searchText)
            }
        }

        // Remove duplicates by phone
        var seen = Set<String>()
        return options.filter {
            let norm = normalizePhone($0.phone)
            if seen.contains(norm) { return false }
            seen.insert(norm)
            return true
        }
    }

    private func normalizePhone(_ phone: String) -> String {
        phone.replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression)
    }

    var body: some View {
        NavigationStack {
            List {
                // Sending from info
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "phone.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Theme.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sending from")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("Phone Number")
                                .font(.subheadline)
                                .fontWeight(.medium)
                        }
                    }
                }

                // Manual number entry
                Section("Enter Number") {
                    HStack {
                        Image(systemName: "number")
                            .foregroundStyle(.secondary)
                        TextField("Phone number", text: $manualNumber)
                            .keyboardType(.phonePad)
                        if !manualNumber.isEmpty {
                            Button {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    onSend(manualNumber, "")
                                }
                            } label: {
                                Image(systemName: "paperplane.fill")
                                    .foregroundStyle(Theme.orange)
                            }
                        }
                    }
                }

                // Phone contacts
                Section {
                    Button {
                        showContactPicker = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "person.crop.circle.badge.plus")
                                .font(.title3)
                                .foregroundStyle(.purple)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Choose from Contacts")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.primary)
                                Text("Select from your phone contacts")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }

                // App contacts
                if !recipientOptions.isEmpty {
                    Section {
                        ForEach(recipientOptions) { option in
                            Button {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    onSend(option.phone, option.name)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: option.source == "Lead" ? "person.circle.fill" : option.source == "Job" ? "person.3.fill" : "doc.text.fill")
                                        .font(.title3)
                                        .foregroundStyle(option.sourceColor)
                                        .frame(width: 30)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(option.name)
                                            .font(.subheadline)
                                            .fontWeight(.medium)
                                            .foregroundStyle(.primary)
                                        Text(option.phone)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(option.source)
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(option.sourceColor)
                                        .clipShape(Capsule())
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        HStack {
                            Text("Leads, Jobs & Bids")
                            Spacer()
                            Text("\(recipientOptions.count)")
                                .font(.caption2)
                                .fontWeight(.bold)
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(Theme.orange)
                                .clipShape(Circle())
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search by name or number")
            .navigationTitle("New Message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .sheet(isPresented: $showContactPicker) {
                ContactPickerView { name, phone in
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        onSend(phone, name)
                    }
                }
            }
        }
    }
}

// MARK: - Contact Picker (Phone Contacts)

struct ContactPickerView: UIViewControllerRepresentable {
    let onSelect: (String, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelect: onSelect)
    }

    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        return picker
    }

    func updateUIViewController(_ uiViewController: CNContactPickerViewController, context: Context) {}

    class Coordinator: NSObject, CNContactPickerDelegate {
        let onSelect: (String, String) -> Void

        init(onSelect: @escaping (String, String) -> Void) {
            self.onSelect = onSelect
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            let name = [contact.givenName, contact.familyName]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            let phone = contact.phoneNumbers.first?.value.stringValue ?? ""
            onSelect(name, phone)
        }

        func contactPickerDidCancel(_ picker: CNContactPickerViewController) {}
    }
}

// MARK: - Message Contact Row

struct MessageContactRow: View {
    let contact: Lead
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                // Avatar with entry type
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: contact.entryType == .job ? "person.3.fill" : "person.circle.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(contact.entryType == .job ? .green : .blue)

                    Image(systemName: "message.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.white)
                        .padding(3)
                        .background(Theme.orange)
                        .clipShape(Circle())
                        .offset(x: 4, y: 4)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(contact.name)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary)

                        // Type badge
                        Text(contact.entryType.rawValue)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(contact.entryType == .job ? .green : .blue)
                            .clipShape(Capsule())
                    }

                    Text(contact.phone)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if contact.entryType == .job && !contact.crewName.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "person.3.sequence.fill")
                                .font(.system(size: 9))
                            Text(contact.crewName)
                                .font(.caption2)
                        }
                        .foregroundStyle(.green)
                    }

                    if !contact.address.isEmpty {
                        Button {
                            openAddressInMaps(contact.address)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "map.fill")
                                    .font(.system(size: 9))
                                Text(contact.address)
                                    .font(.caption2)
                                    .lineLimit(1)
                            }
                            .foregroundStyle(.blue)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer()

                // Status badge
                Text(contact.status.rawValue)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(statusColor(contact.status))
                    .clipShape(Capsule())
            }
            .padding(.vertical, 4)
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

// MARK: - SMS Compose View

struct SMSComposeView: UIViewControllerRepresentable {
    let recipient: String
    let entryType: EntryType
    let contactName: String
    var body: String = ""

    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(dismiss: dismiss)
    }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let vc = MFMessageComposeViewController()
        vc.messageComposeDelegate = context.coordinator
        vc.recipients = [recipient]

        // Set the message body
        if !body.isEmpty {
            vc.body = body
        }

        return vc
    }

    func updateUIViewController(_ uiViewController: MFMessageComposeViewController, context: Context) {}

    class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let dismiss: DismissAction

        init(dismiss: DismissAction) {
            self.dismiss = dismiss
        }

        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            dismiss()
        }
    }
}

#Preview {
    NavigationStack {
        MessagesView()
    }
}
