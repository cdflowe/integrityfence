import SwiftUI
import UIKit

// MARK: - Customer Profile Model

struct CustomerProfile: Codable, Identifiable, Equatable, Hashable {
    let id: UUID
    var name: String
    var phone: String
    var email: String
    var address: String
    var notes: String
    var createdDate: Date
    var linkedBidIDs: [UUID]
    var linkedLeadIDs: [UUID]
    var source: String  // "Phone Call", "Referral", "Walk-In", etc.

    init(id: UUID = UUID(), name: String, phone: String = "", email: String = "",
         address: String = "", notes: String = "", createdDate: Date = Date(),
         linkedBidIDs: [UUID] = [], linkedLeadIDs: [UUID] = [], source: String = "Manual") {
        self.id = id
        self.name = name
        self.phone = phone
        self.email = email
        self.address = address
        self.notes = notes
        self.createdDate = createdDate
        self.linkedBidIDs = linkedBidIDs
        self.linkedLeadIDs = linkedLeadIDs
        self.source = source
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        phone = try c.decodeIfPresent(String.self, forKey: .phone) ?? ""
        email = try c.decodeIfPresent(String.self, forKey: .email) ?? ""
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        createdDate = try c.decodeIfPresent(Date.self, forKey: .createdDate) ?? Date()
        linkedBidIDs = try c.decodeIfPresent([UUID].self, forKey: .linkedBidIDs) ?? []
        linkedLeadIDs = try c.decodeIfPresent([UUID].self, forKey: .linkedLeadIDs) ?? []
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "Manual"
    }
}

// MARK: - Customer Payment Model

struct CustomerPayment: Codable, Identifiable {
    let id: UUID
    let customerID: UUID
    var date: Date
    var amount: Double
    var method: String        // "Cash", "Check", "Card", "Zelle", "Venmo", etc.
    var notes: String
    var bidID: UUID?
    var checkImageFileName: String?
    var attachmentFileNames: [String]

    init(id: UUID = UUID(), customerID: UUID, date: Date = Date(), amount: Double = 0,
         method: String = "Cash", notes: String = "", bidID: UUID? = nil,
         checkImageFileName: String? = nil, attachmentFileNames: [String] = []) {
        self.id = id
        self.customerID = customerID
        self.date = date
        self.amount = amount
        self.method = method
        self.notes = notes
        self.bidID = bidID
        self.checkImageFileName = checkImageFileName
        self.attachmentFileNames = attachmentFileNames
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        customerID = try c.decode(UUID.self, forKey: .customerID)
        date = try c.decode(Date.self, forKey: .date)
        amount = try c.decode(Double.self, forKey: .amount)
        method = try c.decode(String.self, forKey: .method)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        bidID = try c.decodeIfPresent(UUID.self, forKey: .bidID)
        checkImageFileName = try c.decodeIfPresent(String.self, forKey: .checkImageFileName)
        attachmentFileNames = try c.decodeIfPresent([String].self, forKey: .attachmentFileNames) ?? []
    }

    var checkImage: UIImage? {
        guard let f = checkImageFileName else { return nil }
        if let data = StorageManager.shared.readFile(name: f, subfolder: "CheckImages") {
            return UIImage(data: data)
        }
        return nil
    }

    static func saveCheckImage(_ image: UIImage) -> String? {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return nil }
        return StorageManager.shared.saveFile(data: data, subfolder: "CheckImages")
    }

    /// Load an attachment image by file name
    func attachmentImage(for fileName: String) -> UIImage? {
        if let data = StorageManager.shared.readFile(name: fileName, subfolder: "PaymentAttachments") {
            return UIImage(data: data)
        }
        return nil
    }

    /// Whether a file name is an image
    static func isImageFile(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") || lower.hasSuffix(".png") || lower.hasSuffix(".heic")
    }

    /// Save an image as a payment attachment
    static func saveAttachmentImage(_ image: UIImage) -> String? {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return nil }
        return StorageManager.shared.saveFile(data: data, subfolder: "PaymentAttachments")
    }

    /// Save a file as a payment attachment
    static func saveAttachmentFile(_ data: Data, extension ext: String) -> String? {
        return StorageManager.shared.saveFile(data: data, subfolder: "PaymentAttachments", extension: ext)
    }
}

// MARK: - Customer Document Model

struct CustomerDocument: Codable, Identifiable {
    let id: UUID
    let customerID: UUID
    var name: String
    var type: String          // "Contract", "Invoice", "Photo", "Estimate", etc.
    var date: Date
    var fileName: String?

    init(id: UUID = UUID(), customerID: UUID, name: String, type: String = "Document",
         date: Date = Date(), fileName: String? = nil) {
        self.id = id
        self.customerID = customerID
        self.name = name
        self.type = type
        self.date = date
        self.fileName = fileName
    }

    /// Whether this document has an associated file
    var hasFile: Bool { fileName != nil }

    /// Whether this document's file is an image
    var isImage: Bool {
        guard let f = fileName?.lowercased() else { return false }
        return f.hasSuffix(".jpg") || f.hasSuffix(".jpeg") || f.hasSuffix(".png") || f.hasSuffix(".heic")
    }

    /// Whether this document's file is a PDF
    var isPDF: Bool {
        fileName?.lowercased().hasSuffix(".pdf") ?? false
    }

    /// Load the document image (if it's an image file)
    var documentImage: UIImage? {
        guard let f = fileName else { return nil }
        if let data = StorageManager.shared.readFile(name: f, subfolder: "CustomerDocuments") {
            return UIImage(data: data)
        }
        return nil
    }

    /// Load the document file data
    var fileData: Data? {
        guard let f = fileName else { return nil }
        return StorageManager.shared.readFile(name: f, subfolder: "CustomerDocuments")
    }

    /// Save an image as a document file
    static func saveDocumentImage(_ image: UIImage) -> String? {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return nil }
        return StorageManager.shared.saveFile(data: data, subfolder: "CustomerDocuments")
    }

    /// Save arbitrary file data as a document
    static func saveDocumentFile(_ data: Data, extension ext: String) -> String? {
        return StorageManager.shared.saveFile(data: data, subfolder: "CustomerDocuments", extension: ext)
    }
}

// MARK: - Customer Store

@Observable
class CustomerStore {
    static let shared = CustomerStore()

    var customers: [CustomerProfile] = []
    var payments: [CustomerPayment] = []
    var documents: [CustomerDocument] = []

    private let customersKey = "customerProfiles"
    private let paymentsKey = "customerPayments"
    private let documentsKey = "customerDocuments"

    init() { load() }

    // MARK: - Customer CRUD

    func add(_ customer: CustomerProfile) {
        customers.insert(customer, at: 0)
        save()
    }

    func update(_ customer: CustomerProfile) {
        if let idx = customers.firstIndex(where: { $0.id == customer.id }) {
            customers[idx] = customer
            save()
        }
    }

    func delete(_ customer: CustomerProfile) {
        customers.removeAll { $0.id == customer.id }
        payments.removeAll { $0.customerID == customer.id }
        documents.removeAll { $0.customerID == customer.id }
        save()
    }

    func customer(for id: UUID) -> CustomerProfile? {
        customers.first { $0.id == id }
    }

    func linkBid(_ bidID: UUID, to customerID: UUID) {
        if let idx = customers.firstIndex(where: { $0.id == customerID }) {
            if !customers[idx].linkedBidIDs.contains(bidID) {
                customers[idx].linkedBidIDs.append(bidID)
                save()
            }
        }
    }

    func linkLead(_ leadID: UUID, to customerID: UUID) {
        if let idx = customers.firstIndex(where: { $0.id == customerID }) {
            if !customers[idx].linkedLeadIDs.contains(leadID) {
                customers[idx].linkedLeadIDs.append(leadID)
                save()
            }
        }
    }

    @discardableResult
    func ensureProfile(name: String, phone: String = "", address: String = "", source: String = "Auto") -> CustomerProfile? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if let existing = customers.first(where: { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existing
        }
        let profile = CustomerProfile(name: trimmed, phone: phone, address: address, source: source)
        add(profile)
        return profile
    }

    // MARK: - Payment CRUD

    func payments(for customerID: UUID) -> [CustomerPayment] {
        payments.filter { $0.customerID == customerID }.sorted { $0.date > $1.date }
    }

    func totalPayments(for customerID: UUID) -> Double {
        payments(for: customerID).reduce(0) { $0 + $1.amount }
    }

    func addPayment(_ payment: CustomerPayment) {
        payments.append(payment)
        save()
    }

    func updatePayment(_ payment: CustomerPayment) {
        if let idx = payments.firstIndex(where: { $0.id == payment.id }) {
            payments[idx] = payment
            save()
        }
    }

    func deletePayment(_ payment: CustomerPayment) {
        payments.removeAll { $0.id == payment.id }
        save()
    }

    // MARK: - Document CRUD

    func documents(for customerID: UUID) -> [CustomerDocument] {
        documents.filter { $0.customerID == customerID }.sorted { $0.date > $1.date }
    }

    func addDocument(_ doc: CustomerDocument) {
        documents.append(doc)
        save()
    }

    func deleteDocument(_ doc: CustomerDocument) {
        documents.removeAll { $0.id == doc.id }
        save()
    }

    // MARK: - Persistence

    /// Public save for data import
    func forceSave() { save() }

    private func save() {
        if let d = try? JSONEncoder().encode(customers) { UserDefaults.standard.set(d, forKey: customersKey) }
        if let d = try? JSONEncoder().encode(payments) { UserDefaults.standard.set(d, forKey: paymentsKey) }
        if let d = try? JSONEncoder().encode(documents) { UserDefaults.standard.set(d, forKey: documentsKey) }
    }

    private func load() {
        if let d = UserDefaults.standard.data(forKey: customersKey),
           let decoded = try? JSONDecoder().decode([CustomerProfile].self, from: d) { customers = decoded }
        if let d = UserDefaults.standard.data(forKey: paymentsKey),
           let decoded = try? JSONDecoder().decode([CustomerPayment].self, from: d) { payments = decoded }
        if let d = UserDefaults.standard.data(forKey: documentsKey),
           let decoded = try? JSONDecoder().decode([CustomerDocument].self, from: d) { documents = decoded }
    }
}
