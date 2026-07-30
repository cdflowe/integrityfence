import SwiftUI

struct SupplierContact: Codable, Identifiable {
    let id: UUID
    var name: String
    var phone: String
    var email: String
    var notes: String
    var websiteID: UUID?

    init(name: String, phone: String = "", email: String = "", notes: String = "", websiteID: UUID? = nil) {
        self.id = UUID()
        self.name = name
        self.phone = phone
        self.email = email
        self.notes = notes
        self.websiteID = websiteID
    }
}

@Observable
class SupplierContactStore {
    static let shared = SupplierContactStore()
    var contacts: [SupplierContact] = []
    private let key = "supplierContacts"

    init() { load() }

    func add(_ contact: SupplierContact) {
        contacts.insert(contact, at: 0)
        persist()
    }

    func update(_ contact: SupplierContact) {
        if let idx = contacts.firstIndex(where: { $0.id == contact.id }) {
            contacts[idx] = contact
            persist()
        }
    }

    func delete(_ contact: SupplierContact) {
        contacts.removeAll { $0.id == contact.id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(contacts) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([SupplierContact].self, from: data) {
            contacts = decoded
        }
    }
}

struct SupplierContactsView: View {
    @State private var store = SupplierContactStore.shared
    @State private var websiteStore = WebsiteStore.shared
    @State private var showAddContact = false

    var body: some View {
        List {
            if store.contacts.isEmpty {
                Section {
                    VStack(spacing: 16) {
                        Image(systemName: "person.crop.rectangle.stack.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(.tertiary)
                        Text("No supplier contacts")
                            .foregroundStyle(.secondary)
                        Text("Add your supplier reps for quick access")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
            } else {
                ForEach(store.contacts) { contact in
                    SupplierContactRow(contact: contact, websiteStore: websiteStore)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.delete(contact)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                }
            }
        }
        .navigationTitle("Supplier Contacts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddContact = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(Theme.orange)
                        .font(.title3)
                }
            }
        }
        .sheet(isPresented: $showAddContact) {
            AddSupplierContactSheet(store: store, websiteStore: websiteStore)
        }
    }
}

struct SupplierContactRow: View {
    let contact: SupplierContact
    let websiteStore: WebsiteStore

    private var linkedWebsite: SupplierWebsite? {
        guard let wid = contact.websiteID else { return nil }
        return websiteStore.websites.first { $0.id == wid }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "person.circle.fill")
                    .foregroundStyle(Theme.orange)
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(contact.name)
                        .font(.subheadline)
                        .fontWeight(.medium)
                    if let site = linkedWebsite {
                        Text(site.name)
                            .font(.caption)
                            .foregroundStyle(.blue)
                    }
                }
            }

            if !contact.phone.isEmpty {
                HStack(spacing: 8) {
                    Text(contact.phone)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    PhoneActionButtons(phone: contact.phone)
                }
            }

            if !contact.email.isEmpty {
                Button {
                    sendEmail(contact.email)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "envelope.fill")
                        Text(contact.email)
                    }
                    .font(.caption)
                    .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
            }

            if !contact.notes.isEmpty {
                Text(contact.notes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func sendEmail(_ email: String) {
        if let url = URL(string: "mailto:\(email)") {
            UIApplication.shared.open(url)
        }
    }
}

struct AddSupplierContactSheet: View {
    let store: SupplierContactStore
    let websiteStore: WebsiteStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var notes = ""
    @State private var selectedWebsiteID: UUID?

    var body: some View {
        NavigationStack {
            Form {
                Section("Contact Info") {
                    TextField("Name", text: $name)
                    TextField("Phone", text: $phone)
                        .keyboardType(.phonePad)
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                if !websiteStore.websites.isEmpty {
                    Section("Link to Supplier Website") {
                        Picker("Website", selection: $selectedWebsiteID) {
                            Text("None").tag(UUID?.none)
                            ForEach(websiteStore.websites) { site in
                                Text(site.name).tag(UUID?.some(site.id))
                            }
                        }
                    }
                }

                Section("Notes") {
                    TextField("Rep name, account number, etc.", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section {
                    Button {
                        let contact = SupplierContact(
                            name: name, phone: phone, email: email,
                            notes: notes, websiteID: selectedWebsiteID
                        )
                        store.add(contact)
                        dismiss()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Save Contact")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(canSave ? Theme.orange : Color.gray)
                    .disabled(!canSave)
                }
            }
            .navigationTitle("Add Contact")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
    }
}
