import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Vision
import PhotosUI
import MessageUI
import AVKit

enum BidStatus: String, Codable, CaseIterable {
    case working = "Working"
    case out = "Out"
    case accepted = "Accepted"
    case completed = "Completed"
    case lost = "Lost"

    // Keep backward compat: old "Saved" decodes to .working
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "Working": self = .working
        case "Out": self = .out
        case "Accepted": self = .accepted
        case "Completed": self = .completed
        case "Lost": self = .lost
        case "Saved": self = .working   // migrate old data
        default: self = .working
        }
    }

    var color: Color {
        switch self {
        case .working: return .blue
        case .out: return .orange
        case .accepted: return .green
        case .completed: return .purple
        case .lost: return .red
        }
    }

    var icon: String {
        switch self {
        case .working: return "wrench.and.screwdriver.fill"
        case .out: return "clock.arrow.circlepath"
        case .accepted: return "checkmark.circle.fill"
        case .completed: return "flag.checkered"
        case .lost: return "xmark.circle.fill"
        }
    }
}

struct SavedBid: Codable, Identifiable, Hashable {
    static func == (lhs: SavedBid, rhs: SavedBid) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    let id: UUID
    let date: Date
    var category: String
    var fenceDescription: String
    let customerName: String
    let customerPhone: String
    let customerAddress: String
    var footage: Double
    var materialTotal: Double
    var laborTotal: Double
    var removalTotal: Double
    var grandTotal: Double
    var itemsSummary: [SavedLineItem]
    var miscCost: Double
    var status: BidStatus
    var diagramFileName: String?
    var beforePhotoFileNames: [String]
    var afterPhotoFileNames: [String]
    var videoFileNames: [String]
    var eightOneOneDate: Date?       // Date 811 was called
    var eightOneOneTicket: String?   // Ticket number
    var eightOneOneCompleted: Bool
    var acceptedDate: Date?
    var completedDate: Date?
    var savedSections: [SavedFenceSection]

    // 811 status: marks valid for 15 working days from call date
    enum EightOneOneStatus {
        case notCalled          // No 811 date set
        case active             // Within 15 working days
        case expiringSoon       // Within 24 hours of expiring
        case expired            // Past 15 working days
        case completed          // Marked as done

        var icon: String {
            switch self {
            case .notCalled: return "exclamationmark.triangle.fill"
            case .active: return "checkmark.shield.fill"
            case .expiringSoon: return "exclamationmark.shield.fill"
            case .expired: return "xmark.shield.fill"
            case .completed: return "checkmark.seal.fill"
            }
        }

        var color: Color {
            switch self {
            case .notCalled: return .red
            case .active: return .green
            case .expiringSoon: return .orange
            case .expired: return .red
            case .completed: return .blue
            }
        }

        var label: String {
            switch self {
            case .notCalled: return "811 Not Called"
            case .active: return "811 Active"
            case .expiringSoon: return "811 Expiring Soon"
            case .expired: return "811 Expired"
            case .completed: return "811 Completed"
            }
        }
    }

    var eightOneOneStatus: EightOneOneStatus {
        guard let callDate = eightOneOneDate else { return .notCalled }
        if eightOneOneCompleted { return .completed }
        // 15 working days ≈ 21 calendar days
        let expirationDate = Calendar.current.date(byAdding: .day, value: 21, to: callDate) ?? callDate
        let warningDate = Calendar.current.date(byAdding: .hour, value: -24, to: expirationDate) ?? expirationDate
        let now = Date()
        if now > expirationDate { return .expired }
        if now > warningDate { return .expiringSoon }
        return .active
    }

    // Directory for storing diagram images — uses chosen storage folder (Google Drive, etc.) or local
    private static var diagramDir: URL {
        StorageManager.shared.directoryFor("BidDiagrams")
    }

    var diagramURL: URL? {
        guard let f = diagramFileName else { return nil }
        return Self.diagramDir.appendingPathComponent(f)
    }

    var diagramImage: UIImage? {
        guard let f = diagramFileName else { return nil }
        if let data = StorageManager.shared.readFile(name: f, subfolder: "BidDiagrams") {
            return UIImage(data: data)
        }
        return nil
    }

    static func saveDiagramImage(_ image: UIImage) -> String? {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return nil }
        return StorageManager.shared.saveFile(data: data, subfolder: "BidDiagrams")
    }

    // Before/After photo helpers
    static func saveBidPhoto(_ image: UIImage) -> String? {
        guard let data = image.jpegData(compressionQuality: 0.8) else { return nil }
        return StorageManager.shared.saveFile(data: data, subfolder: "BidPhotos")
    }

    func loadBeforePhotos() -> [UIImage] {
        beforePhotoFileNames.compactMap { name in
            StorageManager.shared.readFile(name: name, subfolder: "BidPhotos").flatMap { UIImage(data: $0) }
        }
    }

    func loadAfterPhotos() -> [UIImage] {
        afterPhotoFileNames.compactMap { name in
            StorageManager.shared.readFile(name: name, subfolder: "BidPhotos").flatMap { UIImage(data: $0) }
        }
    }

    static func saveBidVideo(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return StorageManager.shared.saveFile(data: data, subfolder: "BidVideos", extension: "mov")
    }

    func videoURL(for fileName: String) -> URL {
        StorageManager.shared.fileURL(name: fileName, subfolder: "BidVideos")
    }

    mutating func recalculateGrandTotal() {
        grandTotal = materialTotal + laborTotal + removalTotal + miscCost
    }

    func videoThumbnail(for fileName: String) async -> UIImage? {
        let url = videoURL(for: fileName)
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 200, height: 200)
        if let result = try? await generator.image(at: .zero) {
            return UIImage(cgImage: result.image)
        }
        return nil
    }

    init(estimate: EstimateSummary, customerName: String, customerPhone: String = "", customerAddress: String = "", category: String, diagramImage: UIImage? = nil) {
        self.id = UUID()
        self.date = Date()
        self.category = category
        self.fenceDescription = estimate.fenceDescription
        self.customerName = customerName
        self.customerPhone = customerPhone
        self.customerAddress = customerAddress
        self.footage = estimate.sections.reduce(0) { $0 + $1.footage }
        self.materialTotal = estimate.materialTotal
        self.laborTotal = estimate.laborTotal
        self.removalTotal = estimate.removalTotal
        self.grandTotal = estimate.grandTotal
        self.itemsSummary = estimate.items.map {
            SavedLineItem(name: $0.name, quantity: $0.quantity, unitPrice: $0.unitPrice, extendedPrice: $0.extendedPrice, category: $0.category, unit: $0.unit)
        }
        self.miscCost = 0
        self.status = .working
        self.diagramFileName = diagramImage.flatMap { SavedBid.saveDiagramImage($0) }
        self.beforePhotoFileNames = []
        self.afterPhotoFileNames = []
        self.videoFileNames = []
        self.eightOneOneDate = nil
        self.eightOneOneTicket = nil
        self.eightOneOneCompleted = false
        self.acceptedDate = nil
        self.completedDate = nil
        self.savedSections = estimate.sections.map { SavedFenceSection(from: $0) }
    }

    init(id: UUID, date: Date, category: String, fenceDescription: String,
         customerName: String, customerPhone: String = "", customerAddress: String = "",
         footage: Double, materialTotal: Double,
         laborTotal: Double, removalTotal: Double, grandTotal: Double,
         itemsSummary: [SavedLineItem], miscCost: Double = 0, status: BidStatus = .working,
         diagramFileName: String? = nil,
         beforePhotoFileNames: [String] = [],
         afterPhotoFileNames: [String] = [],
         videoFileNames: [String] = [],
         eightOneOneDate: Date? = nil,
         eightOneOneTicket: String? = nil,
         eightOneOneCompleted: Bool = false,
         acceptedDate: Date? = nil,
         completedDate: Date? = nil,
         savedSections: [SavedFenceSection] = []) {
        self.id = id
        self.date = date
        self.category = category
        self.fenceDescription = fenceDescription
        self.customerName = customerName
        self.customerPhone = customerPhone
        self.customerAddress = customerAddress
        self.footage = footage
        self.materialTotal = materialTotal
        self.laborTotal = laborTotal
        self.removalTotal = removalTotal
        self.grandTotal = grandTotal
        self.itemsSummary = itemsSummary
        self.miscCost = miscCost
        self.status = status
        self.diagramFileName = diagramFileName
        self.beforePhotoFileNames = beforePhotoFileNames
        self.afterPhotoFileNames = afterPhotoFileNames
        self.videoFileNames = videoFileNames
        self.eightOneOneDate = eightOneOneDate
        self.eightOneOneTicket = eightOneOneTicket
        self.eightOneOneCompleted = eightOneOneCompleted
        self.acceptedDate = acceptedDate
        self.completedDate = completedDate
        self.savedSections = savedSections
    }

    // Backward compatibility: decode old bids without status/diagramFileName fields
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        date = try container.decode(Date.self, forKey: .date)
        category = try container.decode(String.self, forKey: .category)
        fenceDescription = try container.decode(String.self, forKey: .fenceDescription)
        customerName = try container.decode(String.self, forKey: .customerName)
        customerPhone = try container.decodeIfPresent(String.self, forKey: .customerPhone) ?? ""
        customerAddress = try container.decodeIfPresent(String.self, forKey: .customerAddress) ?? ""
        footage = try container.decode(Double.self, forKey: .footage)
        materialTotal = try container.decode(Double.self, forKey: .materialTotal)
        laborTotal = try container.decode(Double.self, forKey: .laborTotal)
        removalTotal = try container.decode(Double.self, forKey: .removalTotal)
        grandTotal = try container.decode(Double.self, forKey: .grandTotal)
        itemsSummary = try container.decode([SavedLineItem].self, forKey: .itemsSummary)
        miscCost = try container.decodeIfPresent(Double.self, forKey: .miscCost) ?? 0
        status = try container.decodeIfPresent(BidStatus.self, forKey: .status) ?? .working
        diagramFileName = try container.decodeIfPresent(String.self, forKey: .diagramFileName)
        beforePhotoFileNames = try container.decodeIfPresent([String].self, forKey: .beforePhotoFileNames) ?? []
        afterPhotoFileNames = try container.decodeIfPresent([String].self, forKey: .afterPhotoFileNames) ?? []
        videoFileNames = try container.decodeIfPresent([String].self, forKey: .videoFileNames) ?? []
        eightOneOneDate = try container.decodeIfPresent(Date.self, forKey: .eightOneOneDate)
        eightOneOneTicket = try container.decodeIfPresent(String.self, forKey: .eightOneOneTicket)
        eightOneOneCompleted = try container.decodeIfPresent(Bool.self, forKey: .eightOneOneCompleted) ?? false
        acceptedDate = try container.decodeIfPresent(Date.self, forKey: .acceptedDate)
        completedDate = try container.decodeIfPresent(Date.self, forKey: .completedDate)
        savedSections = try container.decodeIfPresent([SavedFenceSection].self, forKey: .savedSections) ?? []
    }
}

struct SavedFenceSection: Codable {
    let label: String
    let footage: Double
    let fenceType: String
    let heightFeet: Int

    var toFenceSection: FenceSection {
        var s = FenceSection(label: label, footage: footage, hasGate: false, gateType: "Walk")
        s.fenceType = fenceType
        s.heightFeet = heightFeet
        return s
    }

    init(from section: FenceSection) {
        self.label = section.label
        self.footage = section.footage
        self.fenceType = section.fenceType
        self.heightFeet = section.heightFeet
    }
}

struct SavedLineItem: Codable {
    let name: String
    let quantity: Double
    let unitPrice: Double
    let extendedPrice: Double
    let category: String
    let unit: String

    init(name: String, quantity: Double, unitPrice: Double, extendedPrice: Double,
         category: String = "", unit: String = "ea") {
        self.name = name
        self.quantity = quantity
        self.unitPrice = unitPrice
        self.extendedPrice = extendedPrice
        self.category = category
        self.unit = unit
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        quantity = try c.decode(Double.self, forKey: .quantity)
        unitPrice = try c.decode(Double.self, forKey: .unitPrice)
        extendedPrice = try c.decode(Double.self, forKey: .extendedPrice)
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? ""
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? "ea"
    }
}

// MARK: - Receipt Tracking

struct Receipt: Codable, Identifiable {
    let id: UUID
    let bidID: UUID
    var date: Date
    var storeName: String
    var amount: Double
    var imageFileName: String?
    var notes: String

    private static var imageDir: URL {
        StorageManager.shared.directoryFor("Receipts")
    }

    var imageURL: URL? {
        guard let f = imageFileName else { return nil }
        return Self.imageDir.appendingPathComponent(f)
    }

    var receiptImage: UIImage? {
        guard let f = imageFileName else { return nil }
        if let data = StorageManager.shared.readFile(name: f, subfolder: "Receipts") {
            return UIImage(data: data)
        }
        return nil
    }

    static func saveImage(_ image: UIImage) -> String? {
        guard let data = image.jpegData(compressionQuality: 0.80) else { return nil }
        return StorageManager.shared.saveFile(data: data, subfolder: "Receipts")
    }

    static func deleteImage(_ fileName: String?) {
        guard let f = fileName else { return }
        StorageManager.shared.deleteFile(name: f, subfolder: "Receipts")
    }
}

@Observable
class ReceiptStore {
    static let shared = ReceiptStore()
    var receipts: [Receipt] = []
    private let key = "bidReceipts"

    init() { load() }

    func receipts(for bidID: UUID) -> [Receipt] {
        receipts.filter { $0.bidID == bidID }
    }

    func totalSpent(for bidID: UUID) -> Double {
        receipts(for: bidID).reduce(0) { $0 + $1.amount }
    }

    func add(_ receipt: Receipt) {
        receipts.insert(receipt, at: 0)
        persist()
    }

    func update(_ receipt: Receipt) {
        if let idx = receipts.firstIndex(where: { $0.id == receipt.id }) {
            receipts[idx] = receipt
            persist()
        }
    }

    func delete(_ receipt: Receipt) {
        Receipt.deleteImage(receipt.imageFileName)
        receipts.removeAll { $0.id == receipt.id }
        persist()
    }

    func deleteAll(for bidID: UUID) {
        let toDelete = receipts(for: bidID)
        for r in toDelete { Receipt.deleteImage(r.imageFileName) }
        receipts.removeAll { $0.bidID == bidID }
        persist()
    }

    /// Public persist for data import
    func forcePersist() { persist() }

    private func persist() {
        if let data = try? JSONEncoder().encode(receipts) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([Receipt].self, from: data) {
            receipts = decoded
        }
    }
}

// MARK: - Receipt OCR

enum ReceiptOCR {
    static func extractTotal(from image: UIImage, completion: @escaping (Double?, String?) -> Void) {
        guard let cgImage = image.cgImage else {
            completion(nil, nil)
            return
        }

        let request = VNRecognizeTextRequest { request, error in
            guard let observations = request.results as? [VNRecognizedTextObservation] else {
                DispatchQueue.main.async { completion(nil, nil) }
                return
            }

            var allLines: [String] = []
            var storeName: String?
            var bestTotal: Double?

            for obs in observations {
                if let candidate = obs.topCandidates(1).first {
                    allLines.append(candidate.string)
                }
            }

            // Try to find store name (usually first non-empty line)
            for line in allLines {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.count >= 3 && !trimmed.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" || $0 == "/" }) {
                    storeName = trimmed
                    break
                }
            }

            // Look for total — scan from bottom up for the largest dollar amount near "total"
            let totalPatterns = ["total", "amount due", "balance due", "grand total", "amount", "sum", "charge"]
            let dollarRegex = try? NSRegularExpression(pattern: "\\$?\\d{1,6}[,.]\\d{2}")

            // First pass: find amounts on lines containing "total"
            for line in allLines.reversed() {
                let lower = line.lowercased()
                let hasTotal = totalPatterns.contains(where: { lower.contains($0) })
                if hasTotal, let amount = extractDollarAmount(from: line, regex: dollarRegex) {
                    if bestTotal == nil || amount > bestTotal! {
                        bestTotal = amount
                    }
                }
            }

            // Fallback: find the largest dollar amount in the bottom half of the receipt
            if bestTotal == nil {
                let bottomHalf = Array(allLines.suffix(allLines.count / 2))
                for line in bottomHalf.reversed() {
                    if let amount = extractDollarAmount(from: line, regex: dollarRegex), amount > 1.0 {
                        if bestTotal == nil || amount > bestTotal! {
                            bestTotal = amount
                        }
                        break
                    }
                }
            }

            DispatchQueue.main.async {
                completion(bestTotal, storeName)
            }
        }

        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        DispatchQueue.global(qos: .userInitiated).async {
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([request])
        }
    }

    private static func extractDollarAmount(from text: String, regex: NSRegularExpression?) -> Double? {
        guard let regex else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, range: range)

        var best: Double?
        for match in matches {
            if let r = Range(match.range, in: text) {
                var numStr = String(text[r])
                numStr = numStr.replacingOccurrences(of: "$", with: "")
                numStr = numStr.replacingOccurrences(of: ",", with: "")
                if let val = Double(numStr), val > 0 {
                    if best == nil || val > best! {
                        best = val
                    }
                }
            }
        }
        return best
    }
}

@Observable
class BidsStore {
    static let shared = BidsStore()
    var bids: [SavedBid] = []
    private let key = "savedBids"

    init() { load() }

    func save(_ bid: SavedBid) {
        bids.insert(bid, at: 0)
        persist()
        if let profile = CustomerStore.shared.ensureProfile(
            name: bid.customerName, phone: bid.customerPhone,
            address: bid.customerAddress, source: "Estimate"
        ) {
            CustomerStore.shared.linkBid(bid.id, to: profile.id)
        }
    }

    func delete(_ bid: SavedBid) {
        bids.removeAll { $0.id == bid.id }
        persist()
    }

    func updateStatus(_ bid: SavedBid, to status: BidStatus) {
        if let idx = bids.firstIndex(where: { $0.id == bid.id }) {
            bids[idx].status = status
            if status == .accepted && bids[idx].acceptedDate == nil {
                bids[idx].acceptedDate = Date()
            }
            if status == .completed && bids[idx].completedDate == nil {
                bids[idx].completedDate = Date()
            }
            persist()
        }
    }

    func updateBid(_ bid: SavedBid) {
        if let idx = bids.firstIndex(where: { $0.id == bid.id }) {
            bids[idx] = bid
            persist()
        }
    }

    func bids(for category: String) -> [SavedBid] {
        bids.filter { $0.category == category }
    }

    var categories: [String] {
        let cats = Set(bids.map(\.category))
        let order = PhotoStore.categories
        return order.filter { cats.contains($0) }
    }

    /// Public persist for data import
    func forcePersist() { persist() }

    private func persist() {
        if let data = try? JSONEncoder().encode(bids) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([SavedBid].self, from: data) {
            bids = decoded
        }
    }
}

// MARK: - Views

struct PreviousBidsView: View {
    @State private var category: FenceCategory = .chainLink
    @State private var chainHeight: FenceHeight = .four
    @State private var woodStyle: WoodFenceStyle = .cedarPrivacy6
    @State private var showFilePicker = false
    @State private var showImportSheet = false
    @State private var pendingImport: BidImportData?
    @State private var docStore = UploadedDocStore.shared
    @State private var showManageSaleOrders = false
    @State private var searchText = ""
    @State private var showExportSheet = false
    @State private var exportURL: URL?
    @State private var showScanOptions = false
    @State private var showBidCamera = false
    @State private var showBidPhotoPicker = false
    @State private var bidPhotoItem: PhotosPickerItem?
    @State private var scanResult: BidPhotoScanner.ScanResult?
    @State private var showScanResult = false
    @State private var isScanning = false

    private var selectedCategory: String {
        if category == .chainLink {
            return "\(chainHeight.label) Chain Link"
        } else {
            return woodStyle.rawValue
        }
    }

    private var filteredBids: [SavedBid] {
        let allBids = BidsStore.shared.bids
        if searchText.isEmpty { return allBids }
        return allBids.filter {
            $0.customerName.localizedCaseInsensitiveContains(searchText) ||
            $0.fenceDescription.localizedCaseInsensitiveContains(searchText)
        }
    }

    private var workingBids: [SavedBid] {
        filteredBids.filter { $0.status == .working }
    }

    private var outBids: [SavedBid] {
        filteredBids.filter { $0.status == .out }
    }

    private var acceptedBids: [SavedBid] {
        filteredBids.filter { $0.status == .accepted }
    }

    private var completedBids: [SavedBid] {
        filteredBids.filter { $0.status == .completed }
    }

    private var lostBids: [SavedBid] {
        filteredBids.filter { $0.status == .lost }
    }

    private var allSearchResults: [SavedBid] {
        if searchText.isEmpty { return [] }
        return BidsStore.shared.bids.filter {
            $0.customerName.localizedCaseInsensitiveContains(searchText) ||
            $0.fenceDescription.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        List {
            if filteredBids.isEmpty && searchText.isEmpty {
                Section {
                    VStack(spacing: 16) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 44))
                            .foregroundStyle(.tertiary)
                        Text("No bids yet")
                            .foregroundStyle(.secondary)
                        Text("Save estimates to build your bid history")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
            }

            if !workingBids.isEmpty {
                Section {
                    ForEach(workingBids) { bid in
                        bidRow(bid, swipeStatuses: [.out, .accepted, .completed, .lost])
                    }
                } header: {
                    HStack {
                        Image(systemName: "wrench.and.screwdriver.fill")
                            .foregroundStyle(.blue)
                        Text("Working — \(workingBids.count)")
                            .foregroundStyle(.blue)
                    }
                }
            }

            if !outBids.isEmpty {
                Section {
                    ForEach(outBids) { bid in
                        bidRow(bid, swipeStatuses: [.accepted, .completed, .lost])
                    }
                } header: {
                    HStack {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(Theme.orange)
                        Text("Out — \(outBids.count)")
                            .foregroundStyle(Theme.orange)
                    }
                }
            }

            if !acceptedBids.isEmpty {
                Section {
                    ForEach(acceptedBids) { bid in
                        bidRow(bid, swipeStatuses: [.working, .out, .completed])
                    }
                } header: {
                    HStack {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                        Text("Accepted — \(acceptedBids.count)")
                            .foregroundStyle(.green)
                    }
                }
            }

            if !completedBids.isEmpty {
                Section {
                    ForEach(completedBids) { bid in
                        bidRow(bid, swipeStatuses: [.working, .out, .accepted])
                    }
                } header: {
                    HStack {
                        Image(systemName: "flag.checkered")
                            .foregroundStyle(.purple)
                        Text("Completed — \(completedBids.count)")
                            .foregroundStyle(.purple)
                    }
                }
            }

            if !lostBids.isEmpty {
                Section {
                    ForEach(lostBids) { bid in
                        bidRow(bid, swipeStatuses: [.working, .out, .accepted])
                    }
                } header: {
                    HStack {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.red)
                        Text("Lost — \(lostBids.count)")
                            .foregroundStyle(.red)
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "Search by customer name")
        .navigationTitle("Bids")
        .navigationBarTitleDisplayMode(.inline)
        .hamburgerMenu()
        .sheet(isPresented: $showExportSheet) {
            if let exportURL {
                ShareSheet(items: [exportURL])
            }
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.pdf]) { result in
            if case .success(let url) = result {
                if let parsed = BidImporter.parse(url: url), !parsed.items.isEmpty {
                    pendingImport = BidImportData(result: parsed)
                    applyDetectedCategory(parsed.detectedCategory)
                    showImportSheet = true
                }
                _ = StorageManager.shared.saveSaleOrder(from: url)
            }
        }
        .sheet(isPresented: $showImportSheet) {
            if let data = pendingImport {
                SaleOrderImportSheet(result: data.result, docStore: docStore) { bid in
                    BidsStore.shared.save(bid)
                    category = bid.category.contains("Chain Link") ? .chainLink : .wood
                    showImportSheet = false
                }
            }
        }
        .sheet(isPresented: $showManageSaleOrders) {
            ManageDocumentsSheet(docStore: docStore, docType: .saleOrder, priceStore: PriceStore.shared)
        }
        .confirmationDialog("Scan a Bid", isPresented: $showScanOptions) {
            Button("Take Photo") { showBidCamera = true }
            Button("Choose from Library") { showBidPhotoPicker = true }
            Button("Cancel", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $showBidCamera) {
            BidCameraView { image in
                processBidImage(image)
            }
        }
        .photosPicker(isPresented: $showBidPhotoPicker, selection: $bidPhotoItem, matching: .images)
        .onChange(of: bidPhotoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    processBidImage(image)
                }
                bidPhotoItem = nil
            }
        }
        .sheet(isPresented: $showScanResult) {
            if let scanResult {
                BidScanResultSheet(result: scanResult, selectedCategory: selectedCategory) {
                    showScanResult = false
                }
            }
        }
        .overlay {
            if isScanning {
                ZStack {
                    Color.black.opacity(0.4).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView()
                            .scaleEffect(1.5)
                            .tint(.white)
                        Text("Scanning bid...")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .padding(40)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    @ViewBuilder
    private func bidRow(_ bid: SavedBid, swipeStatuses: [BidStatus]) -> some View {
        NavigationLink {
            if bid.status == .working {
                EstimateResultView(bid: bid)
            } else {
                BidDetailView(bid: bid)
            }
        } label: {
            BidRow(bid: bid)
        }
        .swipeActions(edge: .leading) {
            ForEach(swipeStatuses, id: \.self) { status in
                Button {
                    BidsStore.shared.updateStatus(bid, to: status)
                } label: {
                    Label(status.rawValue, systemImage: status.icon)
                }
                .tint(status.color)
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                BidsStore.shared.delete(bid)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func processBidImage(_ image: UIImage) {
        isScanning = true
        BidPhotoScanner.scan(image: image) { result in
            var enriched = result
            // Fill in prices from the app's price list for items missing prices
            BidPhotoScanner.fillPricesFromStore(&enriched.items)
            // Recalculate totals if items got priced
            if enriched.subtotal == 0 {
                let itemTotal = enriched.items.reduce(0) { $0 + $1.extendedPrice }
                if itemTotal > 0 { enriched.subtotal = itemTotal }
            }
            scanResult = enriched
            isScanning = false
            showScanResult = true
        }
    }

    private func applyDetectedCategory(_ detected: String) {
        let allChain = FenceHeight.allCases.map { "\($0.label) Chain Link" }
        if allChain.contains(detected) {
            category = .chainLink
            if detected.contains("4'") { chainHeight = .four }
            else if detected.contains("5'") { chainHeight = .five }
            else if detected.contains("6'") { chainHeight = .six }
        } else if let style = WoodFenceStyle.allCases.first(where: { $0.rawValue == detected }) {
            category = .wood
            woodStyle = style
        }
    }

    private func exportBidsToExcel() -> URL? {
        let bids = BidsStore.shared.bids
        guard !bids.isEmpty else { return nil }

        let dateFmt = DateFormatter()
        dateFmt.dateStyle = .short

        func escapeXML(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;")
             .replacingOccurrences(of: "<", with: "&lt;")
             .replacingOccurrences(of: ">", with: "&gt;")
             .replacingOccurrences(of: "\"", with: "&quot;")
        }

        var rows = ""
        // Header row
        let headers = ["Date", "Customer", "Category", "Description", "Status", "Materials", "Labor", "Removal", "Total"]
        rows += "<Row>"
        for h in headers {
            rows += "<Cell ss:StyleID=\"header\"><Data ss:Type=\"String\">\(h)</Data></Cell>"
        }
        rows += "</Row>\n"

        // Data rows
        for bid in bids {
            rows += "<Row>"
            rows += "<Cell><Data ss:Type=\"String\">\(escapeXML(dateFmt.string(from: bid.date)))</Data></Cell>"
            rows += "<Cell><Data ss:Type=\"String\">\(escapeXML(bid.customerName))</Data></Cell>"
            rows += "<Cell><Data ss:Type=\"String\">\(escapeXML(bid.category))</Data></Cell>"
            rows += "<Cell><Data ss:Type=\"String\">\(escapeXML(bid.fenceDescription))</Data></Cell>"
            rows += "<Cell><Data ss:Type=\"String\">\(bid.status.rawValue)</Data></Cell>"
            rows += "<Cell ss:StyleID=\"currency\"><Data ss:Type=\"Number\">\(String(format: "%.2f", bid.materialTotal))</Data></Cell>"
            rows += "<Cell ss:StyleID=\"currency\"><Data ss:Type=\"Number\">\(String(format: "%.2f", bid.laborTotal))</Data></Cell>"
            rows += "<Cell ss:StyleID=\"currency\"><Data ss:Type=\"Number\">\(String(format: "%.2f", bid.removalTotal))</Data></Cell>"
            rows += "<Cell ss:StyleID=\"currency\"><Data ss:Type=\"Number\">\(String(format: "%.2f", bid.grandTotal))</Data></Cell>"
            rows += "</Row>\n"
        }

        let xml = """
        <?xml version="1.0"?>
        <?mso-application progid="Excel.Sheet"?>
        <Workbook xmlns="urn:schemas-microsoft-com:office:spreadsheet"
         xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet">
         <Styles>
          <Style ss:ID="Default" ss:Name="Normal">
           <Font ss:FontName="Arial" ss:Size="11"/>
          </Style>
          <Style ss:ID="header">
           <Font ss:FontName="Arial" ss:Size="11" ss:Bold="1" ss:Color="#FFFFFF"/>
           <Interior ss:Color="#ED8C23" ss:Pattern="Solid"/>
           <Alignment ss:Horizontal="Center"/>
          </Style>
          <Style ss:ID="currency">
           <NumberFormat ss:Format="$#,##0.00"/>
          </Style>
         </Styles>
         <Worksheet ss:Name="Bids">
          <Table>
           <Column ss:Width="80"/>
           <Column ss:Width="140"/>
           <Column ss:Width="130"/>
           <Column ss:Width="180"/>
           <Column ss:Width="80"/>
           <Column ss:Width="100"/>
           <Column ss:Width="100"/>
           <Column ss:Width="100"/>
           <Column ss:Width="100"/>
           \(rows)
          </Table>
         </Worksheet>
        </Workbook>
        """

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("IntegrityFence_Bids.xls")
        try? xml.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

struct BidImportData: Identifiable {
    let id = UUID()
    let result: BidImportResult
}

struct BidImportPreviewSheet: View {
    let result: BidImportResult
    let onSave: (SavedBid) -> Void

    @State private var category: FenceCategory
    @State private var chainHeight: FenceHeight
    @State private var woodStyle: WoodFenceStyle
    @State private var customerName: String
    @State private var saved = false
    @Environment(\.dismiss) private var dismiss

    init(result: BidImportResult, initialCategory: FenceCategory,
         initialHeight: FenceHeight, initialStyle: WoodFenceStyle,
         onSave: @escaping (SavedBid) -> Void) {
        self.result = result
        self.onSave = onSave
        _category = State(initialValue: initialCategory)
        _chainHeight = State(initialValue: initialHeight)
        _woodStyle = State(initialValue: initialStyle)
        _customerName = State(initialValue: result.customerName)
    }

    private var selectedCategory: String {
        if category == .chainLink {
            return "\(chainHeight.label) Chain Link"
        } else {
            return woodStyle.rawValue
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Image(systemName: "doc.text.magnifyingglass")
                            .foregroundStyle(Theme.orange)
                            .font(.title2)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(result.items.count) line items found")
                                .font(.headline)
                            if !result.detectedCategory.isEmpty {
                                Text("Detected: \(result.detectedCategory)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Bid Details") {
                    TextField("Customer Name", text: $customerName)

                    Picker("Fence Type", selection: $category) {
                        ForEach(FenceCategory.allCases) { cat in
                            Text(cat.rawValue).tag(cat)
                        }
                    }

                    if category == .chainLink {
                        Picker("Height", selection: $chainHeight) {
                            ForEach(FenceHeight.allCases) { h in
                                Text(h.label).tag(h)
                            }
                        }
                    } else {
                        Picker("Style", selection: $woodStyle) {
                            ForEach(WoodFenceStyle.allCases) { s in
                                Text(s.rawValue).tag(s)
                            }
                        }
                    }
                }

                Section("Line Items") {
                    ForEach(Array(result.items.enumerated()), id: \.offset) { _, item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.subheadline)
                                    .lineLimit(2)
                                Text("\(formattedQty(item.quantity)) @ $\(item.unitPrice, specifier: "%.4f")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("$\(item.extendedPrice, specifier: "%.2f")")
                                .font(.subheadline)
                                .fontWeight(.medium)
                        }
                    }
                }

                Section("Totals") {
                    if result.salesTotal > 0 {
                        LabeledPrice(label: "Materials", value: result.salesTotal)
                    }
                    if result.taxTotal > 0 {
                        LabeledPrice(label: "Tax", value: result.taxTotal)
                    }
                    HStack {
                        Text("Total")
                            .font(.headline)
                        Spacer()
                        Text("$\(result.grandTotal, specifier: "%.2f")")
                            .font(.headline)
                            .foregroundStyle(Theme.orange)
                    }
                }

                Section {
                    Button {
                        let bid = SavedBid(
                            id: UUID(),
                            date: Date(),
                            category: selectedCategory,
                            fenceDescription: "\(selectedCategory) — Sale Order",
                            customerName: customerName,
                            footage: 0,
                            materialTotal: result.salesTotal + result.taxTotal,
                            laborTotal: 0,
                            removalTotal: 0,
                            grandTotal: result.grandTotal,
                            itemsSummary: result.items
                        )
                        onSave(bid)
                        saved = true
                    } label: {
                        HStack {
                            Spacer()
                            if saved {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.white)
                                Text("Saved")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.white)
                            } else {
                                Image(systemName: "square.and.arrow.down")
                                    .foregroundStyle(.white)
                                Text("Save Bid")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.white)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(saved ? Color.green : Theme.orange)
                    .disabled(saved)
                }
            }
            .navigationTitle("Import Bid")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func formattedQty(_ qty: Double) -> String {
        qty == qty.rounded() ? "\(Int(qty))" : String(format: "%.1f", qty)
    }
}

struct BidRow: View {
    let bid: SavedBid
    private var auth: AuthManager { AuthManager.shared }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(bid.customerName.isEmpty ? "Unnamed Job" : bid.customerName)
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Image(systemName: bid.status.icon)
                        .font(.caption2)
                        .foregroundStyle(bid.status.color)
                    Text(bid.status.rawValue)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(bid.status.color)
                        .clipShape(Capsule())

                    // 811 badge for accepted/completed bids
                    if bid.status == .accepted || bid.status == .completed {
                        let status811 = bid.eightOneOneStatus
                        HStack(spacing: 2) {
                            Image(systemName: status811.icon)
                                .font(.system(size: 8))
                            Text("811")
                                .font(.system(size: 7, weight: .heavy))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(status811.color)
                        .clipShape(Capsule())
                    }
                }
                HStack(spacing: 4) {
                    Text(bid.category.isEmpty ? bid.fenceDescription : bid.category)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if bid.footage > 0 {
                        Text("•")
                            .font(.caption2)
                            .foregroundStyle(.quaternary)
                        Text("\(Int(bid.footage)) ft")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(bid.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            if auth.canViewCosts {
                Text("$\(bid.grandTotal, specifier: "%.2f")")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.orange)
            }
        }
        .padding(.vertical, 2)
    }
}

struct BidDetailView: View {
    let bidID: UUID
    private let fallbackBid: SavedBid
    @State private var bidsStore = BidsStore.shared
    @State private var previewURL: IdentifiableURL?
    @State private var receiptStore = ReceiptStore.shared
    @State private var mileageStore = MileageStore.shared

    init(bid: SavedBid) {
        self.bidID = bid.id
        self.fallbackBid = bid
    }

    private var bid: SavedBid {
        bidsStore.bids.first(where: { $0.id == bidID }) ?? fallbackBid
    }

    private var linkedCustomerProfile: CustomerProfile? {
        let store = CustomerStore.shared
        if let match = store.customers.first(where: { $0.linkedBidIDs.contains(bidID) }) {
            return match
        }
        guard !bid.customerName.isEmpty else { return nil }
        return store.customers.first(where: {
            $0.name.localizedCaseInsensitiveCompare(bid.customerName) == .orderedSame
        })
    }
    @State private var showAddReceipt = false
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var receiptImageToProcess: UIImage?
    @State private var showReceiptEditor = false

    // Before & After gallery state
    @State private var beforePhotoItems: [PhotosPickerItem] = []
    @State private var afterPhotoItems: [PhotosPickerItem] = []
    @State private var showBeforeCamera = false
    @State private var showAfterCamera = false
    @State private var showBeforePicker = false
    @State private var showAfterPicker = false
    @State private var selectedBeforePhoto: PhotosPickerItem?
    @State private var selectedAfterPhoto: PhotosPickerItem?
    @State private var fullScreenImage: UIImage?
    @State private var showFullScreenPhoto = false
    @State private var showVideoPicker = false
    @State private var showVideoRecorder = false
    @State private var playingVideoURL: URL?
    @State private var showVideoPlayer = false
    @State private var shareBeforeAfterURL: IdentifiableURL?
    @State private var shareBidURL: IdentifiableURL?
    @State private var show811Sheet = false

    private var bidReceipts: [Receipt] {
        receiptStore.receipts(for: bid.id)
    }

    private var totalSpent: Double {
        receiptStore.totalSpent(for: bid.id)
    }

    private var budgetDiff: Double {
        bid.grandTotal - totalSpent
    }

    // Mileage
    private var bidMileageTrips: [MileageTrip] {
        mileageStore.trips(for: bid.id)
    }

    private var bidTotalMiles: Double {
        mileageStore.totalMiles(for: bid.id)
    }

    private var bidMileageDeduction: Double {
        mileageStore.totalDeduction(for: bid.id)
    }

    private var bidSections: [FenceSection] {
        if !bid.savedSections.isEmpty {
            return bid.savedSections.map { $0.toFenceSection }
        }
        let height = EstimateResultView.parseHeight(from: bid.fenceDescription)
        let footage = bid.footage > 0 ? bid.footage : EstimateResultView.parseFootage(from: bid.itemsSummary)
        guard footage > 0 else { return [] }
        var section = FenceSection(label: "Section 1", footage: footage, hasGate: false, gateType: "Walk")
        section.fenceType = bid.fenceDescription
        section.heightFeet = height
        return [section]
    }

    private func switchFenceType(section: FenceSection, to newFenceType: String, estimate: EstimateSummary) {
        var updated = bid
        updated.fenceDescription = newFenceType
        updated.category = categorize(newFenceType)
        updated.materialTotal = estimate.materialTotal
        updated.laborTotal = estimate.laborTotal
        updated.grandTotal = estimate.grandTotal + updated.miscCost + updated.removalTotal
        updated.itemsSummary = estimate.items.map {
            SavedLineItem(name: $0.name, quantity: $0.quantity, unitPrice: $0.unitPrice,
                          extendedPrice: $0.extendedPrice, category: $0.category, unit: $0.unit)
        }
        if let idx = updated.savedSections.firstIndex(where: {
            $0.label == section.label && $0.footage == section.footage
        }) {
            updated.savedSections[idx] = SavedFenceSection(from: {
                var s = section
                s.fenceType = newFenceType
                return s
            }())
        }
        laborText = String(format: "%.2f", updated.laborTotal)
        grandTotalText = String(format: "%.2f", updated.grandTotal)
        bidsStore.updateBid(updated)
    }

    private func categorize(_ fenceType: String) -> String {
        let lower = fenceType.lowercased()
        if lower.contains("chain") { return "Chain Link" }
        if lower.contains("vinyl") || lower.contains("pvc") { return "Vinyl" }
        if lower.contains("aluminum") || lower.contains("iron") { return "Metal" }
        if lower.contains("wire") { return "Wire" }
        if lower.contains("composite") { return "Composite" }
        return "Wood"
    }

    @State private var showAssignMileageSheet = false

    @State private var auth = AuthManager.shared
    @State private var pickupChecked: Set<String> = []
    @State private var pickupListURL: IdentifiableURL?
    @State private var showPickupList = true
    @State private var showSummaryItems = false
    @State private var expandedPickupCategories: Set<String> = []
    @State private var laborText: String = ""
    @State private var miscText: String = ""
    @State private var laborInitialized = false
    @State private var grandTotalText: String = ""
    @State private var grandTotalInitialized = false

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
            // Header
            Section {
                HStack {
                    Image("IntegrityLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 44)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Saved Bid")
                            .font(.headline)
                            .foregroundStyle(Theme.orange)
                        Text(bid.date.formatted(date: .long, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // Customer section
            Section("Customer") {
                if !bid.customerName.isEmpty {
                    if let profile = linkedCustomerProfile {
                        NavigationLink {
                            CustomerDetailView(customer: profile)
                        } label: {
                            HStack {
                                Text("Customer")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                HStack(spacing: 6) {
                                    Text(bid.customerName)
                                        .font(.subheadline)
                                    Image(systemName: "person.crop.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.green)
                                }
                            }
                        }
                    } else {
                        LabeledRow(label: "Customer", value: bid.customerName)
                    }
                }
                if !bid.customerPhone.isEmpty {
                    PhoneActionButtons(phone: bid.customerPhone, style: .row)
                }
                if !bid.customerAddress.isEmpty {
                    Button {
                        openInMaps(address: bid.customerAddress)
                    } label: {
                        HStack {
                            Text("Address")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            HStack(spacing: 4) {
                                Image(systemName: "map.fill")
                                    .font(.caption)
                                Text(bid.customerAddress)
                                    .font(.subheadline)
                            }
                            .foregroundStyle(Theme.orange)
                        }
                    }
                }
                HStack {
                    Text("Fence")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        ForEach(PhotoStore.categories, id: \.self) { cat in
                            Button {
                                if let idx = bidsStore.bids.firstIndex(where: { $0.id == bid.id }) {
                                    bidsStore.bids[idx].category = cat
                                    bidsStore.bids[idx].fenceDescription = cat
                                    bidsStore.updateBid(bidsStore.bids[idx])
                                }
                            } label: {
                                if cat == bid.category {
                                    Label(cat, systemImage: "checkmark")
                                } else {
                                    Text(cat)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(bid.fenceDescription)
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                        }
                        .foregroundStyle(Theme.orange)
                    }
                }
            }

            Section {
                HStack {
                    Text("Status")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        ForEach(BidStatus.allCases, id: \.self) { status in
                            Button {
                                BidsStore.shared.updateStatus(bid, to: status)
                            } label: {
                                Label(status.rawValue, systemImage: status.icon)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: bid.status.icon)
                                .font(.caption)
                            Text(bid.status.rawValue)
                                .font(.subheadline)
                                .fontWeight(.medium)
                        }
                        .foregroundStyle(bid.status.color)
                    }
                }
            } header: {
                Text("Bid Status")
            }

            Section("Fence Sections") {
                let secs = bidSections
                ForEach(secs) { section in
                    SectionComparisonRow(section: section) { newFenceType, estimate in
                        switchFenceType(section: section, to: newFenceType, estimate: estimate)
                    }
                }
                HStack {
                    Text("Total").font(.subheadline).fontWeight(.semibold)
                    Spacer()
                    Text("\(Int(secs.reduce(0) { $0 + $1.footage })) ft")
                        .font(.subheadline).fontWeight(.semibold).foregroundStyle(Theme.orange)
                }
            }

            // 811 Call Status — shown for accepted and completed bids
            if bid.status == .accepted || bid.status == .completed {
                Section {
                    let status811 = bid.eightOneOneStatus

                    // Status banner
                    HStack(spacing: 12) {
                        Image(systemName: status811.icon)
                            .font(.title2)
                            .foregroundStyle(status811.color)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(status811.label)
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(status811.color)
                            if let callDate = bid.eightOneOneDate {
                                let expDate = Calendar.current.date(byAdding: .day, value: 21, to: callDate) ?? callDate
                                Text("Called: \(callDate.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("Expires: \(expDate.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption)
                                    .foregroundStyle(status811 == .expired ? .red : status811 == .expiringSoon ? .orange : .secondary)
                            } else {
                                Text("811 has not been called for this job")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }
                        Spacer()
                    }

                    // Ticket number
                    if let ticket = bid.eightOneOneTicket, !ticket.isEmpty {
                        HStack {
                            Text("Ticket #")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(ticket)
                                .font(.subheadline.monospaced())
                                .foregroundStyle(.primary)
                        }
                    }

                    // Mark 811 Called button
                    if bid.eightOneOneDate == nil {
                        Button {
                            show811Sheet = true
                        } label: {
                            HStack {
                                Spacer()
                                Image(systemName: "phone.fill")
                                    .foregroundStyle(.white)
                                Text("Mark 811 Called")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.white)
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(Color.orange)
                    } else if bid.eightOneOneCompleted {
                        Button {
                            var updated = bid
                            updated.eightOneOneCompleted = false
                            bidsStore.updateBid(updated)
                        } label: {
                            HStack {
                                Image(systemName: "arrow.uturn.backward")
                                Text("Reopen 811")
                                    .font(.subheadline)
                            }
                            .foregroundStyle(.secondary)
                        }
                    } else {
                        Button {
                            var updated = bid
                            updated.eightOneOneCompleted = true
                            bidsStore.updateBid(updated)
                        } label: {
                            HStack {
                                Spacer()
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.white)
                                Text("Mark 811 Completed")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.white)
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(Color.blue)

                        // Update / Renew
                        Button {
                            show811Sheet = true
                        } label: {
                            HStack {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                Text(bid.eightOneOneStatus == .expired ? "Renew 811 Call" : "Update 811 Info")
                                    .font(.subheadline)
                            }
                            .foregroundStyle(Theme.orange)
                        }
                    }
                } header: {
                    HStack(spacing: 6) {
                        Image(systemName: "phone.badge.checkmark")
                            .foregroundStyle(.orange)
                        Text("811 Utility Locate")
                            .foregroundStyle(.orange)
                    }
                } footer: {
                    Text("TN law requires 811 be called 3 working days before digging. Marks are valid for 15 working days (≈21 calendar days).")
                }
            }

            // Material Pickup List — visible to everyone, no prices
            Section {
                // Expand/collapse header row
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        showPickupList.toggle()
                    }
                } label: {
                    HStack {
                        Text("\(bid.itemsSummary.count) items")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        HStack(spacing: 4) {
                            Text(showPickupList ? "Collapse" : "Expand")
                                .font(.caption)
                                .foregroundStyle(Theme.orange)
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(Theme.orange)
                                .rotationEffect(.degrees(showPickupList ? 90 : 0))
                        }
                    }
                }
                .buttonStyle(.plain)

                if showPickupList {
                    ForEach(groupedItems, id: \.category) { group in
                        // Category header — tap to expand/collapse
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                if expandedPickupCategories.contains(group.category) {
                                    expandedPickupCategories.remove(group.category)
                                } else {
                                    expandedPickupCategories.insert(group.category)
                                }
                            }
                        } label: {
                            HStack {
                                Text(group.category)
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(Theme.orange)
                                    .textCase(.uppercase)
                                Text("(\(group.items.count))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .rotationEffect(.degrees(expandedPickupCategories.contains(group.category) ? 90 : 0))
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)

                        if expandedPickupCategories.contains(group.category) {
                            ForEach(Array(group.items.enumerated()), id: \.offset) { _, item in
                                Button {
                                    let key = item.name
                                    if pickupChecked.contains(key) {
                                        pickupChecked.remove(key)
                                    } else {
                                        pickupChecked.insert(key)
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: pickupChecked.contains(item.name) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(pickupChecked.contains(item.name) ? .green : .gray)
                                            .font(.title3)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.name)
                                                .font(.subheadline)
                                                .fontWeight(.medium)
                                                .foregroundStyle(.primary)
                                                .strikethrough(pickupChecked.contains(item.name))
                                            Text("\(formattedQty(item.quantity)) \(item.unit)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }

                                        Spacer()

                                        Text(formattedQty(item.quantity))
                                            .font(.title3)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(Theme.orange)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    HStack {
                        Text("Progress")
                            .font(.subheadline)
                        Spacer()
                        Text("\(pickupChecked.count) / \(bid.itemsSummary.count)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: Double(pickupChecked.count), total: Double(max(bid.itemsSummary.count, 1)))
                        .tint(.green)
                }
            } header: {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "cart.fill")
                            .foregroundStyle(Theme.orange)
                        Text("Material Pickup List")
                    }
                    Spacer()
                    Button {
                        if let url = renderPickupListPDF() {
                            pickupListURL = IdentifiableURL(url: url)
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.subheadline)
                            .foregroundStyle(Theme.orange)
                    }
                }
            }

            // Summary — hidden from crew
            if auth.canViewCosts {
                Section("Summary") {
                    // Materials header — tap to expand/collapse
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            showSummaryItems.toggle()
                        }
                    } label: {
                        HStack {
                            Text("Materials Subtotal")
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("$\(bid.materialTotal, specifier: "%.2f")")
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(showSummaryItems ? 90 : 0))
                        }
                    }
                    .buttonStyle(.plain)

                    if showSummaryItems {
                        ForEach(bid.itemsSummary, id: \.name) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(.subheadline)
                                    Text("\(formattedQty(item.quantity)) @ $\(item.unitPrice, specifier: "%.2f")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("$\(item.extendedPrice, specifier: "%.2f")")
                                    .font(.subheadline)
                            }
                        }
                    }

                    Divider()

                    LabeledPrice(label: "Materials (with tax)", value: bid.materialTotal)

                    HStack {
                        Text("Labor")
                            .font(.subheadline)
                        Spacer()
                        HStack(spacing: 2) {
                            Text("$")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            TextField("0.00", text: $laborText)
                                .font(.subheadline)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 80)
                                .onChange(of: laborText) { _, newVal in
                                    if let val = Double(newVal) {
                                        var updated = bid
                                        updated.laborTotal = val
                                        updated.recalculateGrandTotal()
                                        bidsStore.updateBid(updated)
                                    }
                                }
                        }
                    }

                    HStack {
                        Text("Misc.")
                            .font(.subheadline)
                        Spacer()
                        HStack(spacing: 2) {
                            Text("$")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            TextField("0.00", text: $miscText)
                                .font(.subheadline)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 80)
                                .onChange(of: miscText) { _, newVal in
                                    if let val = Double(newVal) {
                                        var updated = bid
                                        updated.miscCost = val
                                        updated.recalculateGrandTotal()
                                        bidsStore.updateBid(updated)
                                    }
                                }
                        }
                    }

                    if bid.removalTotal > 0 {
                        LabeledPrice(label: "Removal", value: bid.removalTotal)
                    }
                    HStack {
                        Text("Grand Total")
                            .font(.headline)
                        Spacer()
                        if bid.status != .completed && bid.status != .accepted {
                            HStack(spacing: 4) {
                                Text("$")
                                    .font(.headline)
                                    .foregroundStyle(Theme.orange)
                                TextField("0.00", text: $grandTotalText)
                                    .font(.headline)
                                    .foregroundStyle(Theme.orange)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 100)
                                Button {
                                    saveGrandTotal()
                                } label: {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            Text("$\(bid.grandTotal, specifier: "%.2f")")
                                .font(.headline)
                                .foregroundStyle(Theme.orange)
                        }
                    }
                    .padding(.vertical, 4)
                }

                // Cost Tracking Section — for accepted and completed bids (lead only)
                if bid.status == .accepted || bid.status == .completed {
                    Section {
                        HStack {
                            Text("Bid Amount")
                                .font(.subheadline)
                            Spacer()
                            Text("$\(bid.grandTotal, specifier: "%.2f")")
                                .font(.subheadline)
                        }
                        HStack {
                            Text("Total Spent")
                                .font(.subheadline)
                            Spacer()
                            Text("$\(totalSpent, specifier: "%.2f")")
                                .font(.subheadline)
                                .foregroundStyle(totalSpent > bid.grandTotal ? .red : .green)
                        }
                        HStack {
                            Text(budgetDiff >= 0 ? "Under Budget" : "Over Budget")
                                .font(.headline)
                            Spacer()
                            Text("$\(abs(budgetDiff), specifier: "%.2f")")
                                .font(.headline)
                                .foregroundStyle(budgetDiff >= 0 ? .green : .red)
                        }
                        .padding(.vertical, 4)

                        if bid.grandTotal > 0 {
                            let pct = totalSpent / bid.grandTotal
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Budget Used")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(Int(pct * 100))%")
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(pct > 1.0 ? .red : pct > 0.9 ? Theme.orange : .green)
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(Color.gray.opacity(0.2))
                                            .frame(height: 8)
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(pct > 1.0 ? Color.red : pct > 0.9 ? Theme.orange : Color.green)
                                            .frame(width: min(geo.size.width * pct, geo.size.width), height: 8)
                                    }
                                }
                                .frame(height: 8)
                            }
                        }
                    } header: {
                        HStack {
                            Image(systemName: "chart.bar.fill")
                                .foregroundStyle(Theme.orange)
                            Text("Cost Tracking")
                                .foregroundStyle(Theme.orange)
                        }
                    }
                }
            }

            // Receipts — visible to everyone (crew can upload receipts)
            Section {
                if bidReceipts.isEmpty {
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            Image(systemName: "receipt")
                                .font(.system(size: 28))
                                .foregroundStyle(.tertiary)
                            Text("No receipts yet")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 12)
                        Spacer()
                    }
                } else {
                    ForEach(bidReceipts) { receipt in
                        NavigationLink {
                            ReceiptDetailView(receipt: receipt)
                        } label: {
                            HStack {
                                if receipt.receiptImage != nil {
                                    Image(systemName: "photo.fill")
                                        .foregroundStyle(Theme.orange)
                                        .frame(width: 24)
                                } else {
                                    Image(systemName: "receipt")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 24)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(receipt.storeName.isEmpty ? "Receipt" : receipt.storeName)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                    Text(receipt.date.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                    if !receipt.notes.isEmpty {
                                        Text(receipt.notes)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                if auth.canViewCosts {
                                    Text("$\(receipt.amount, specifier: "%.2f")")
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(Theme.orange)
                                }
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                receiptStore.delete(receipt)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }

                Button {
                    showAddReceipt = true
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(.green)
                        Text("Add Receipt")
                            .foregroundStyle(.green)
                            .fontWeight(.medium)
                    }
                }
                .buttonStyle(.borderless)
            } header: {
                HStack {
                    Image(systemName: "receipt")
                        .foregroundStyle(.green)
                    Text("Receipts — \(bidReceipts.count)")
                        .foregroundStyle(.green)
                }
            }

            // Mileage — visible to everyone
            Section {
                if bidMileageTrips.isEmpty {
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            Image(systemName: "car.fill")
                                .font(.system(size: 28))
                                .foregroundStyle(.tertiary)
                            Text("No mileage tracked")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 12)
                        Spacer()
                    }
                } else {
                    // Summary row
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(format: "%.1f miles total", bidTotalMiles))
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            Text("\(bidMileageTrips.count) trip\(bidMileageTrips.count == 1 ? "" : "s")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(String(format: "$%.2f", bidMileageDeduction))
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(.green)
                    }
                    .padding(.vertical, 4)

                    ForEach(bidMileageTrips) { trip in
                        HStack {
                            Image(systemName: "location.fill")
                                .foregroundStyle(Theme.orange)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(format: "%.1f mi", trip.distanceMiles))
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                if !trip.startAddress.isEmpty || !trip.endAddress.isEmpty {
                                    Text([trip.startAddress, trip.endAddress].filter { !$0.isEmpty }.joined(separator: " → "))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Text(trip.startDate.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            Spacer()
                            Text(String(format: "$%.2f", trip.distanceMiles * MileageSettings.shared.irsRate))
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                        .swipeActions(edge: .trailing) {
                            Button {
                                mileageStore.unassignTrip(trip.id)
                            } label: {
                                Label("Remove", systemImage: "xmark.circle")
                            }
                            .tint(.orange)
                        }
                    }
                }

                Button {
                    showAssignMileageSheet = true
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Theme.orange)
                        Text("Assign Mileage")
                            .foregroundStyle(Theme.orange)
                            .fontWeight(.medium)
                    }
                }
                .buttonStyle(.borderless)
            } header: {
                HStack {
                    Image(systemName: "car.fill")
                        .foregroundStyle(Theme.orange)
                    Text("Mileage — \(bidMileageTrips.count)")
                        .foregroundStyle(Theme.orange)
                }
            }

            if let diagram = bid.diagramImage {
                Section("Diagram") {
                    Image(uiImage: diagram)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }

            // Job Media Gallery
            Section {
                    // Before Photos
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("BEFORE")
                                .font(.caption)
                                .fontWeight(.bold)
                                .foregroundStyle(.red)
                            Spacer()
                            Menu {
                                Button {
                                    showBeforeCamera = true
                                } label: {
                                    Label("Take Photo", systemImage: "camera")
                                }
                                Button {
                                    showBeforePicker = true
                                } label: {
                                    Label("Choose from Library", systemImage: "photo.on.rectangle")
                                }
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(Theme.orange)
                            }
                        }

                        let beforeImages = bid.loadBeforePhotos()
                        if beforeImages.isEmpty {
                            HStack {
                                Spacer()
                                VStack(spacing: 6) {
                                    Image(systemName: "photo")
                                        .font(.title2)
                                        .foregroundStyle(.tertiary)
                                    Text("No before photos")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 16)
                                Spacer()
                            }
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(beforeImages.enumerated()), id: \.offset) { index, img in
                                        ZStack(alignment: .topTrailing) {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 100, height: 100)
                                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                                .onTapGesture {
                                                    fullScreenImage = img
                                                    showFullScreenPhoto = true
                                                }

                                            Button {
                                                removeBeforePhoto(at: index)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(.white)
                                                    .background(Circle().fill(.black.opacity(0.5)))
                                            }
                                            .offset(x: -4, y: 4)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Divider()

                    // After Photos
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("AFTER")
                                .font(.caption)
                                .fontWeight(.bold)
                                .foregroundStyle(.green)
                            Spacer()
                            Menu {
                                Button {
                                    showAfterCamera = true
                                } label: {
                                    Label("Take Photo", systemImage: "camera")
                                }
                                Button {
                                    showAfterPicker = true
                                } label: {
                                    Label("Choose from Library", systemImage: "photo.on.rectangle")
                                }
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(Theme.orange)
                            }
                        }

                        let afterImages = bid.loadAfterPhotos()
                        if afterImages.isEmpty {
                            HStack {
                                Spacer()
                                VStack(spacing: 6) {
                                    Image(systemName: "photo")
                                        .font(.title2)
                                        .foregroundStyle(.tertiary)
                                    Text("No after photos")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 16)
                                Spacer()
                            }
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(afterImages.enumerated()), id: \.offset) { index, img in
                                        ZStack(alignment: .topTrailing) {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 100, height: 100)
                                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                                .onTapGesture {
                                                    fullScreenImage = img
                                                    showFullScreenPhoto = true
                                                }

                                            Button {
                                                removeAfterPhoto(at: index)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(.white)
                                                    .background(Circle().fill(.black.opacity(0.5)))
                                            }
                                            .offset(x: -4, y: 4)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Share side-by-side button
                    if !bid.loadBeforePhotos().isEmpty && !bid.loadAfterPhotos().isEmpty {
                        Divider()
                        Button {
                            if let url = renderBeforeAfterComposite() {
                                shareBeforeAfterURL = IdentifiableURL(url: url)
                            }
                        } label: {
                            HStack {
                                Spacer()
                                Image(systemName: "square.and.arrow.up")
                                Text("Share Before & After")
                                    .fontWeight(.semibold)
                                Spacer()
                            }
                            .foregroundStyle(Theme.orange)
                            .padding(.vertical, 4)
                        }
                    }

                    Divider()

                    // Videos
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("VIDEOS")
                                .font(.caption)
                                .fontWeight(.bold)
                                .foregroundStyle(.blue)
                            Spacer()
                            Menu {
                                Button {
                                    showVideoRecorder = true
                                } label: {
                                    Label("Record Video", systemImage: "video.fill")
                                }
                                Button {
                                    showVideoPicker = true
                                } label: {
                                    Label("Choose from Library", systemImage: "film.stack")
                                }
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(Theme.orange)
                            }
                        }

                        if bid.videoFileNames.isEmpty {
                            HStack {
                                Spacer()
                                VStack(spacing: 6) {
                                    Image(systemName: "video.slash")
                                        .font(.title2)
                                        .foregroundStyle(.tertiary)
                                    Text("No videos")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 16)
                                Spacer()
                            }
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(bid.videoFileNames.enumerated()), id: \.offset) { index, fileName in
                                        ZStack(alignment: .topTrailing) {
                                            ZStack {
                                                VideoThumbnailView(bid: bid, fileName: fileName)
                                                Image(systemName: "play.circle.fill")
                                                    .font(.title)
                                                    .foregroundStyle(.white.opacity(0.9))
                                                    .shadow(radius: 2)
                                            }
                                            .frame(width: 100, height: 100)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                            .onTapGesture {
                                                playingVideoURL = bid.videoURL(for: fileName)
                                                showVideoPlayer = true
                                            }

                                            Button {
                                                removeVideo(at: index)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(.white)
                                                    .background(Circle().fill(.black.opacity(0.5)))
                                            }
                                            .offset(x: -4, y: 4)
                                        }
                                    }
                                }
                            }
                        }
                    }
                } header: {
                    HStack(spacing: 6) {
                        Image(systemName: "photo.stack.fill")
                            .foregroundStyle(.purple)
                        Text("Job Media")
                            .foregroundStyle(.purple)
                    }
                }

            // Preview & Share Estimate — hidden from crew and completed bids
            if auth.canViewCosts && bid.status != .completed {
                Section {
                    Button {
                        if let url = renderBidPDF() {
                            previewURL = IdentifiableURL(url: url)
                        }
                    } label: {
                        HStack {
                            Spacer()
                            Image(systemName: "eye.fill")
                                .foregroundStyle(.white)
                            Text("Preview Estimate")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Color.blue)

                    Button {
                        if let url = renderBidPartsPDF() {
                            shareBidURL = IdentifiableURL(url: url)
                        }
                    } label: {
                        HStack {
                            Spacer()
                            Image(systemName: "square.and.arrow.up")
                                .foregroundStyle(.white)
                            Text("Share Bid Details")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Theme.orange)
                }
            }
        }
        .navigationTitle(bid.customerName.isEmpty ? "Bid Detail" : bid.customerName)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $previewURL) { item in
            PDFPreviewView(url: item.url)
        }
        .sheet(item: $shareBidURL) { item in
            ShareSheet(items: [item.url])
        }
        .sheet(isPresented: $show811Sheet) {
            EightOneOneSheet(bid: bid) { updatedDate, ticket in
                var updated = bid
                updated.eightOneOneDate = updatedDate
                updated.eightOneOneTicket = ticket
                bidsStore.updateBid(updated)
            }
        }
        .sheet(item: $pickupListURL) { item in
            ShareSheet(items: [item.url])
        }
        .confirmationDialog("Add Receipt", isPresented: $showAddReceipt) {
            Button("Take Photo") { showCamera = true }
            Button("Choose from Library") { showPhotoPicker = true }
            Button("Enter Manually") {
                let newReceipt = Receipt(id: UUID(), bidID: bid.id, date: Date(), storeName: "", amount: 0, imageFileName: nil, notes: "")
                receiptStore.add(newReceipt)
                receiptImageToProcess = nil
                showReceiptEditor = true
            }
            Button("Cancel", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPickerView { image in
                processReceiptImage(image)
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhoto, matching: .images)
        .onChange(of: selectedPhoto) { _, newVal in
            guard let item = newVal else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    processReceiptImage(img)
                }
            }
        }
        .sheet(isPresented: $showReceiptEditor) {
            if let lastReceipt = receiptStore.receipts(for: bid.id).first {
                ReceiptEditorSheet(receipt: lastReceipt, scannedImage: receiptImageToProcess)
            }
        }
        // Before & After photo modifiers
        .fullScreenCover(isPresented: $showBeforeCamera) {
            CameraPickerView { image in
                addBeforePhoto(image)
            }
        }
        .fullScreenCover(isPresented: $showAfterCamera) {
            CameraPickerView { image in
                addAfterPhoto(image)
            }
        }
        .photosPicker(isPresented: $showBeforePicker, selection: $selectedBeforePhoto, matching: .images)
        .onChange(of: selectedBeforePhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    addBeforePhoto(img)
                }
                selectedBeforePhoto = nil
            }
        }
        .photosPicker(isPresented: $showAfterPicker, selection: $selectedAfterPhoto, matching: .images)
        .onChange(of: selectedAfterPhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    addAfterPhoto(img)
                }
                selectedAfterPhoto = nil
            }
        }
        .fullScreenCover(isPresented: $showFullScreenPhoto) {
            if let img = fullScreenImage {
                NavigationStack {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .background(.black)
                        .ignoresSafeArea()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Done") { showFullScreenPhoto = false }
                                    .foregroundStyle(.white)
                            }
                        }
                        .toolbarBackground(.hidden, for: .navigationBar)
                }
            }
        }
        .sheet(item: $shareBeforeAfterURL) { item in
            ShareSheet(items: [item.url])
        }
        .sheet(isPresented: $showVideoPicker) {
            VideoPickerView { url in
                addVideo(from: url)
            }
        }
        .fullScreenCover(isPresented: $showVideoRecorder) {
            VideoCameraView { url in
                addVideo(from: url)
            }
        }
        .fullScreenCover(isPresented: $showVideoPlayer) {
            if let url = playingVideoURL {
                VideoPlayerFullScreen(url: url) {
                    showVideoPlayer = false
                }
            }
        }
        .sheet(isPresented: $showAssignMileageSheet) {
            AssignMileageToBidSheet(bidID: bid.id, bidName: bid.customerName)
        }
        .onAppear {
            if expandedPickupCategories.isEmpty {
                expandedPickupCategories = Set(groupedItems.map(\.category))
            }
            if !laborInitialized {
                laborText = String(format: "%.2f", bid.laborTotal)
                miscText = bid.miscCost > 0 ? String(format: "%.2f", bid.miscCost) : ""
                laborInitialized = true
            }
            if !grandTotalInitialized {
                grandTotalText = String(format: "%.2f", bid.grandTotal)
                grandTotalInitialized = true
            }
        }
    }

    private func saveGrandTotal() {
        guard let value = Double(grandTotalText), value >= 0 else { return }
        var updated = bid
        updated.grandTotal = value
        bidsStore.updateBid(updated)
    }

    private func processReceiptImage(_ image: UIImage) {
        let fileName = Receipt.saveImage(image)
        let newReceipt = Receipt(id: UUID(), bidID: bid.id, date: Date(), storeName: "", amount: 0, imageFileName: fileName, notes: "")
        receiptStore.add(newReceipt)
        receiptImageToProcess = image

        // Run OCR to pre-fill
        ReceiptOCR.extractTotal(from: image) { total, store in
            if let lastReceipt = receiptStore.receipts(for: bid.id).first {
                var updated = lastReceipt
                if let total { updated.amount = total }
                if let store { updated.storeName = store }
                receiptStore.update(updated)
            }
            showReceiptEditor = true
        }
    }

    // MARK: - Share Bid Parts & Pricing PDF

    private func renderBidPartsPDF() -> URL? {
        let pageW: CGFloat = 612
        let pageH: CGFloat = 792
        let margin: CGFloat = 36
        let contentW = pageW - margin * 2
        let orange = UIColor(red: 0.93, green: 0.55, blue: 0.14, alpha: 1.0)

        let dateFmt = DateFormatter()
        dateFmt.dateStyle = .medium

        let format = UIGraphicsPDFRendererFormat()
        let renderer = UIGraphicsPDFRenderer(
            bounds: CGRect(x: 0, y: 0, width: pageW, height: pageH),
            format: format
        )

        let data = renderer.pdfData { ctx in
            var y: CGFloat = 0

            func newPage() {
                ctx.beginPage()
                y = margin
            }

            func ensureSpace(_ needed: CGFloat) {
                if y + needed > pageH - margin { newPage() }
            }

            @discardableResult
            func drawText(_ text: String, x: CGFloat, yPos: CGFloat, width: CGFloat,
                          font: UIFont, color: UIColor = .black, alignment: NSTextAlignment = .left) -> CGFloat {
                let style = NSMutableParagraphStyle()
                style.alignment = alignment
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
                let rect = CGRect(x: x, y: yPos, width: width, height: 999)
                let boundingRect = (text as NSString).boundingRect(with: rect.size, options: .usesLineFragmentOrigin, attributes: attrs, context: nil)
                (text as NSString).draw(in: CGRect(x: x, y: yPos, width: width, height: boundingRect.height), withAttributes: attrs)
                return boundingRect.height
            }

            func drawLine(y lineY: CGFloat, color: UIColor = .lightGray) {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: margin, y: lineY))
                path.addLine(to: CGPoint(x: pageW - margin, y: lineY))
                color.setStroke()
                path.lineWidth = 0.5
                path.stroke()
            }

            // Column widths
            let colItem: CGFloat = contentW - 180
            let colQty: CGFloat = 45
            let colUnit: CGFloat = 55
            let colExt: CGFloat = 80

            // --- Page 1 ---
            newPage()

            // Logo
            if let logo = UIImage(named: "IntegrityLogo") {
                let logoH: CGFloat = 40
                let logoW = logoH * (logo.size.width / logo.size.height)
                logo.draw(in: CGRect(x: margin, y: y, width: logoW, height: logoH))
            }

            let h = drawText("Bid Parts & Pricing", x: margin, yPos: y + 4, width: contentW,
                             font: .boldSystemFont(ofSize: 18), color: orange, alignment: .right)
            y += max(h, 40) + 8

            drawLine(y: y)
            y += 8

            // Customer & job info
            if !bid.customerName.isEmpty {
                let h2 = drawText("Customer: \(bid.customerName)", x: margin, yPos: y, width: contentW, font: .systemFont(ofSize: 12))
                y += h2 + 4
            }
            if !bid.customerAddress.isEmpty {
                let h2 = drawText("Address: \(bid.customerAddress)", x: margin, yPos: y, width: contentW, font: .systemFont(ofSize: 12))
                y += h2 + 4
            }
            if !bid.category.isEmpty {
                let h2 = drawText("Fence Type: \(bid.category)", x: margin, yPos: y, width: contentW, font: .systemFont(ofSize: 12))
                y += h2 + 4
            }
            let dateH = drawText("Date: \(dateFmt.string(from: bid.date))", x: margin, yPos: y, width: contentW, font: .systemFont(ofSize: 12))
            y += dateH + 4
            let statusH = drawText("Status: \(bid.status.rawValue)", x: margin, yPos: y, width: contentW, font: .systemFont(ofSize: 12))
            y += statusH + 12

            drawLine(y: y, color: orange)
            y += 10

            // Table header
            let headerBG = UIColor(red: 0.93, green: 0.55, blue: 0.14, alpha: 0.15)
            headerBG.setFill()
            UIBezierPath(rect: CGRect(x: margin, y: y, width: contentW, height: 22)).fill()

            drawText("Item", x: margin + 4, yPos: y + 4, width: colItem, font: .boldSystemFont(ofSize: 10), color: .darkGray)
            drawText("Qty", x: margin + colItem, yPos: y + 4, width: colQty, font: .boldSystemFont(ofSize: 10), color: .darkGray, alignment: .right)
            drawText("Unit $", x: margin + colItem + colQty, yPos: y + 4, width: colUnit, font: .boldSystemFont(ofSize: 10), color: .darkGray, alignment: .right)
            drawText("Ext. $", x: margin + colItem + colQty + colUnit, yPos: y + 4, width: colExt, font: .boldSystemFont(ofSize: 10), color: .darkGray, alignment: .right)
            y += 24

            // Group items by category
            var currentCategory = ""
            var runningTotal: Double = 0

            for item in bid.itemsSummary {
                let cat = item.category.isEmpty ? "Materials" : item.category

                // Category header
                if cat != currentCategory {
                    ensureSpace(36)
                    y += 4
                    let catBG = UIColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1.0)
                    catBG.setFill()
                    UIBezierPath(rect: CGRect(x: margin, y: y, width: contentW, height: 18)).fill()
                    drawText(cat.uppercased(), x: margin + 4, yPos: y + 3, width: contentW,
                             font: .boldSystemFont(ofSize: 9), color: .darkGray)
                    y += 20
                    currentCategory = cat
                }

                ensureSpace(24)

                // Item row
                let nameH = drawText(item.name, x: margin + 4, yPos: y + 2, width: colItem - 8,
                                     font: .systemFont(ofSize: 10))
                drawText(formattedQty(item.quantity), x: margin + colItem, yPos: y + 2, width: colQty,
                         font: .systemFont(ofSize: 10), alignment: .right)
                drawText("$\(String(format: "%.2f", item.unitPrice))", x: margin + colItem + colQty, yPos: y + 2, width: colUnit,
                         font: .systemFont(ofSize: 10), alignment: .right)
                drawText("$\(String(format: "%.2f", item.extendedPrice))", x: margin + colItem + colQty + colUnit, yPos: y + 2, width: colExt,
                         font: .boldSystemFont(ofSize: 10), color: .darkGray, alignment: .right)

                runningTotal += item.extendedPrice
                y += max(nameH, 14) + 4
                drawLine(y: y)
                y += 2
            }

            // Totals section
            ensureSpace(120)
            y += 12
            drawLine(y: y, color: orange)
            y += 10

            // Materials subtotal
            let matLabel = "Materials Subtotal (\(bid.itemsSummary.count) items)"
            drawText(matLabel, x: margin, yPos: y, width: contentW - 90,
                     font: .systemFont(ofSize: 11))
            drawText("$\(String(format: "%.2f", runningTotal))", x: pageW - margin - 90, yPos: y, width: 90,
                     font: .systemFont(ofSize: 11), alignment: .right)
            y += 18

            // Tax
            let taxRate = AppSettings.shared.taxRate
            let taxAmount = bid.materialTotal - runningTotal
            drawText("Sales Tax (\(String(format: "%.2f", taxRate))%)", x: margin, yPos: y, width: contentW - 90,
                     font: .systemFont(ofSize: 11))
            drawText("$\(String(format: "%.2f", taxAmount))", x: pageW - margin - 90, yPos: y, width: 90,
                     font: .systemFont(ofSize: 11), alignment: .right)
            y += 18

            // Materials total
            drawText("Materials Total", x: margin, yPos: y, width: contentW - 90,
                     font: .boldSystemFont(ofSize: 12))
            drawText("$\(String(format: "%.2f", bid.materialTotal))", x: pageW - margin - 90, yPos: y, width: 90,
                     font: .boldSystemFont(ofSize: 12), alignment: .right)
            y += 20

            drawLine(y: y)
            y += 8

            // Labor
            drawText("Build Labor", x: margin, yPos: y, width: contentW - 90,
                     font: .systemFont(ofSize: 11))
            drawText("$\(String(format: "%.2f", bid.laborTotal))", x: pageW - margin - 90, yPos: y, width: 90,
                     font: .systemFont(ofSize: 11), alignment: .right)
            y += 18

            // Removal
            if bid.removalTotal > 0 {
                drawText("Removal", x: margin, yPos: y, width: contentW - 90,
                         font: .systemFont(ofSize: 11))
                drawText("$\(String(format: "%.2f", bid.removalTotal))", x: pageW - margin - 90, yPos: y, width: 90,
                         font: .systemFont(ofSize: 11), alignment: .right)
                y += 18
            }

            // Grand total
            y += 4
            drawLine(y: y, color: orange)
            y += 8
            drawText("Grand Total", x: margin, yPos: y, width: contentW - 90,
                     font: .boldSystemFont(ofSize: 14), color: orange)
            drawText("$\(String(format: "%.2f", bid.grandTotal))", x: pageW - margin - 90, yPos: y, width: 90,
                     font: .boldSystemFont(ofSize: 14), color: orange, alignment: .right)
            y += 22

            // Profit info
            if bid.grandTotal > 0 {
                let profitPct = (bid.laborTotal / bid.grandTotal) * 100
                drawText("Profit (Labor): $\(String(format: "%.2f", bid.laborTotal)) (\(String(format: "%.1f", profitPct))%)",
                         x: margin, yPos: y, width: contentW,
                         font: .systemFont(ofSize: 10), color: profitPct < AppSettings.shared.baseProfitMargin ? .red : UIColor(red: 0, green: 0.5, blue: 0, alpha: 1))
                y += 16
            }

            // Footer
            ensureSpace(40)
            y += 12
            drawLine(y: y, color: orange)
            y += 6
            drawText("\(CompanyInfo.name) — Bid Parts & Pricing Detail",
                     x: margin, yPos: y, width: contentW,
                     font: .italicSystemFont(ofSize: 9), color: .gray, alignment: .center)
        }

        let fileName = "Bid_Detail_\(bid.customerName.replacingOccurrences(of: " ", with: "_")).pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url)
            return url
        } catch { return nil }
    }

    // MARK: - Before & After Photo Helpers

    private func addBeforePhoto(_ image: UIImage) {
        guard let fileName = SavedBid.saveBidPhoto(image) else { return }
        var updated = bid
        updated.beforePhotoFileNames.append(fileName)
        bidsStore.updateBid(updated)
    }

    private func addAfterPhoto(_ image: UIImage) {
        guard let fileName = SavedBid.saveBidPhoto(image) else { return }
        var updated = bid
        updated.afterPhotoFileNames.append(fileName)
        bidsStore.updateBid(updated)
    }

    private func removeBeforePhoto(at index: Int) {
        var updated = bid
        guard index < updated.beforePhotoFileNames.count else { return }
        let fileName = updated.beforePhotoFileNames.remove(at: index)
        StorageManager.shared.deleteFile(name: fileName, subfolder: "BidPhotos")
        bidsStore.updateBid(updated)
    }

    private func removeAfterPhoto(at index: Int) {
        var updated = bid
        guard index < updated.afterPhotoFileNames.count else { return }
        let fileName = updated.afterPhotoFileNames.remove(at: index)
        StorageManager.shared.deleteFile(name: fileName, subfolder: "BidPhotos")
        bidsStore.updateBid(updated)
    }

    private func addVideo(from sourceURL: URL) {
        guard let fileName = SavedBid.saveBidVideo(sourceURL) else { return }
        var updated = bid
        updated.videoFileNames.append(fileName)
        bidsStore.updateBid(updated)
    }

    private func removeVideo(at index: Int) {
        var updated = bid
        guard index < updated.videoFileNames.count else { return }
        let fileName = updated.videoFileNames.remove(at: index)
        StorageManager.shared.deleteFile(name: fileName, subfolder: "BidVideos")
        bidsStore.updateBid(updated)
    }

    private func renderBeforeAfterComposite() -> URL? {
        let beforeImages = bid.loadBeforePhotos()
        let afterImages = bid.loadAfterPhotos()
        guard let bImg = beforeImages.first, let aImg = afterImages.first else { return nil }

        let size = CGSize(width: 1200, height: 680)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            UIColor.black.setFill()
            UIBezierPath(rect: CGRect(origin: .zero, size: size)).fill()

            let halfW = size.width / 2 - 10
            let photoY: CGFloat = 50
            let photoH = size.height - 60

            bImg.draw(in: CGRect(x: 5, y: photoY, width: halfW, height: photoH))
            aImg.draw(in: CGRect(x: size.width / 2 + 5, y: photoY, width: halfW, height: photoH))

            let beforeAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 24),
                .foregroundColor: UIColor.red
            ]
            ("BEFORE" as NSString).draw(at: CGPoint(x: halfW / 2 - 40, y: 12), withAttributes: beforeAttrs)

            let afterAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 24),
                .foregroundColor: UIColor.green
            ]
            ("AFTER" as NSString).draw(at: CGPoint(x: size.width / 2 + halfW / 2 - 30, y: 12), withAttributes: afterAttrs)

            // Customer name at the bottom
            if !bid.customerName.isEmpty {
                let nameAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 14),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.7)
                ]
                (bid.customerName as NSString).draw(at: CGPoint(x: 10, y: size.height - 22), withAttributes: nameAttrs)
            }
        }

        guard let jpeg = image.jpegData(compressionQuality: 0.9) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("before_after_\(bid.id.uuidString).jpg")
        try? jpeg.write(to: url)
        return url
    }

    private func formattedQty(_ qty: Double) -> String {
        qty == qty.rounded() ? "\(Int(qty))" : String(format: "%.1f", qty)
    }

    private func renderBidPDF() -> URL? {
        let estimate = EstimateSummary(
            fenceDescription: bid.fenceDescription,
            items: bid.itemsSummary.map {
                MaterialLineItem(category: "", name: $0.name, quantity: $0.quantity, unit: "ea", unitPrice: $0.unitPrice)
            },
            laborTotal: bid.laborTotal,
            removalFootage: 0,
            customerName: bid.customerName
        )
        return EstimatePDFRenderer.renderToFile(
            estimate: estimate,
            customerName: bid.customerName.isEmpty ? nil : bid.customerName,
            customerTotal: bid.grandTotal,
            diagramImage: bid.diagramImage
        )
    }

    private func openInMaps(address: String) {
        openAddressInMaps(address)
    }

    // MARK: - Pickup List PDF

    private func renderPickupListPDF() -> URL? {
        let pageW: CGFloat = 612
        let pageH: CGFloat = 792
        let margin: CGFloat = 36
        let contentW = pageW - margin * 2
        let orange = UIColor(red: 0.93, green: 0.55, blue: 0.14, alpha: 1.0)

        let dateFmt = DateFormatter()
        dateFmt.dateStyle = .medium

        let format = UIGraphicsPDFRendererFormat()
        let renderer = UIGraphicsPDFRenderer(
            bounds: CGRect(x: 0, y: 0, width: pageW, height: pageH),
            format: format
        )

        let data = renderer.pdfData { ctx in
            var y: CGFloat = 0

            func newPage() {
                ctx.beginPage()
                y = margin
            }

            func ensureSpace(_ needed: CGFloat) {
                if y + needed > pageH - margin { newPage() }
            }

            func drawText(_ text: String, x: CGFloat, yPos: CGFloat, width: CGFloat,
                          font: UIFont, color: UIColor = .black, alignment: NSTextAlignment = .left) -> CGFloat {
                let style = NSMutableParagraphStyle()
                style.alignment = alignment
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
                let rect = CGRect(x: x, y: yPos, width: width, height: 999)
                let boundingRect = (text as NSString).boundingRect(with: rect.size, options: .usesLineFragmentOrigin, attributes: attrs, context: nil)
                (text as NSString).draw(in: CGRect(x: x, y: yPos, width: width, height: boundingRect.height), withAttributes: attrs)
                return boundingRect.height
            }

            func drawLine(y lineY: CGFloat, color: UIColor = .lightGray) {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: margin, y: lineY))
                path.addLine(to: CGPoint(x: pageW - margin, y: lineY))
                color.setStroke()
                path.lineWidth = 0.5
                path.stroke()
            }

            // --- Page 1 ---
            newPage()

            // Logo + header
            if let logo = UIImage(named: "IntegrityLogo") {
                let logoH: CGFloat = 40
                let logoW = logoH * (logo.size.width / logo.size.height)
                logo.draw(in: CGRect(x: margin, y: y, width: logoW, height: logoH))
            }

            let h = drawText("Material Pickup List",
                             x: margin, yPos: y + 4, width: contentW,
                             font: .boldSystemFont(ofSize: 18), color: orange, alignment: .right)
            y += max(h, 40) + 8

            // Customer / job info
            drawLine(y: y)
            y += 8

            if !bid.customerName.isEmpty {
                let h2 = drawText("Customer: \(bid.customerName)",
                                  x: margin, yPos: y, width: contentW,
                                  font: .systemFont(ofSize: 12))
                y += h2 + 4
            }

            if !bid.category.isEmpty {
                let h2 = drawText("Fence Type: \(bid.category)",
                                  x: margin, yPos: y, width: contentW,
                                  font: .systemFont(ofSize: 12))
                y += h2 + 4
            }

            if !bid.customerAddress.isEmpty {
                let h2 = drawText("Address: \(bid.customerAddress)",
                                  x: margin, yPos: y, width: contentW,
                                  font: .systemFont(ofSize: 12))
                y += h2 + 4
            }

            let dateH = drawText("Date: \(dateFmt.string(from: bid.date))",
                                 x: margin, yPos: y, width: contentW,
                                 font: .systemFont(ofSize: 12))
            y += dateH + 12

            drawLine(y: y)
            y += 12

            // Table header
            let colCheck: CGFloat = 30
            let colItem = contentW - colCheck - 80
            let colQty: CGFloat = 80

            let headerBG = UIColor(red: 0.93, green: 0.55, blue: 0.14, alpha: 0.15)
            headerBG.setFill()
            UIBezierPath(rect: CGRect(x: margin, y: y, width: contentW, height: 22)).fill()

            _ = drawText("☐", x: margin + 4, yPos: y + 3, width: colCheck,
                         font: .systemFont(ofSize: 11), color: .darkGray)
            _ = drawText("Item", x: margin + colCheck, yPos: y + 4, width: colItem,
                         font: .boldSystemFont(ofSize: 11), color: .darkGray)
            _ = drawText("Qty", x: margin + colCheck + colItem, yPos: y + 4, width: colQty,
                         font: .boldSystemFont(ofSize: 11), color: .darkGray, alignment: .right)
            y += 24

            // Items grouped by category
            for group in groupedItems {
                ensureSpace(30)

                // Category header
                let catBG = UIColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1.0)
                catBG.setFill()
                UIBezierPath(rect: CGRect(x: margin, y: y, width: contentW, height: 20)).fill()
                _ = drawText(group.category.uppercased(),
                             x: margin + colCheck, yPos: y + 3, width: colItem + colQty,
                             font: .boldSystemFont(ofSize: 10), color: .darkGray)
                y += 22

                for item in group.items {
                    ensureSpace(24)

                    // Checkbox
                    let boxRect = CGRect(x: margin + 6, y: y + 3, width: 12, height: 12)
                    UIColor.gray.setStroke()
                    let boxPath = UIBezierPath(roundedRect: boxRect, cornerRadius: 2)
                    boxPath.lineWidth = 1
                    boxPath.stroke()

                    // Item name
                    let nameH = drawText(item.name,
                                         x: margin + colCheck, yPos: y + 2, width: colItem - 8,
                                         font: .systemFont(ofSize: 11))

                    // Quantity + unit
                    let qtyText = "\(formattedQty(item.quantity)) \(item.unit)"
                    _ = drawText(qtyText,
                                 x: margin + colCheck + colItem, yPos: y + 2, width: colQty,
                                 font: .boldSystemFont(ofSize: 11), color: orange, alignment: .right)

                    y += max(nameH, 14) + 6
                    drawLine(y: y)
                    y += 2
                }

                y += 6
            }

            // Total items count
            y += 8
            let totalText = "Total Items: \(bid.itemsSummary.count)"
            _ = drawText(totalText, x: margin, yPos: y, width: contentW,
                         font: .boldSystemFont(ofSize: 12), color: orange)
            y += 20

            // Footer
            y += 12
            drawLine(y: y, color: orange)
            y += 8
            _ = drawText("\(CompanyInfo.name) — Material Pickup List",
                         x: margin, yPos: y, width: contentW,
                         font: .italicSystemFont(ofSize: 9), color: .gray, alignment: .center)
        }

        let fileName = "Pickup_List_\(bid.customerName.replacingOccurrences(of: " ", with: "_")).pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url)
            return url
        } catch { return nil }
    }
}

// MARK: - Receipt Editor Sheet

struct ReceiptEditorSheet: View {
    @State var receipt: Receipt
    var scannedImage: UIImage?
    @State private var amountText: String
    @Environment(\.dismiss) private var dismiss
    @State private var receiptStore = ReceiptStore.shared

    init(receipt: Receipt, scannedImage: UIImage? = nil) {
        _receipt = State(initialValue: receipt)
        _amountText = State(initialValue: receipt.amount > 0 ? String(format: "%.2f", receipt.amount) : "")
        self.scannedImage = scannedImage
    }

    var body: some View {
        NavigationStack {
            Form {
                if let img = scannedImage ?? receipt.receiptImage {
                    Section {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .frame(maxWidth: .infinity)
                    }
                }

                Section("Receipt Details") {
                    TextField("Store Name", text: $receipt.storeName)
                    HStack {
                        Text("$")
                            .foregroundStyle(.secondary)
                        TextField("Amount", text: $amountText)
                            .keyboardType(.decimalPad)
                            .onChange(of: amountText) { _, val in
                                receipt.amount = Double(val) ?? 0
                            }
                    }
                    DatePicker("Date", selection: $receipt.date, displayedComponents: .date)
                    TextField("Notes (optional)", text: $receipt.notes, axis: .vertical)
                        .lineLimit(2...4)
                }

                if receipt.amount > 0 {
                    Section {
                        HStack {
                            Text("Receipt Total")
                                .font(.headline)
                            Spacer()
                            Text("$\(receipt.amount, specifier: "%.2f")")
                                .font(.headline)
                                .foregroundStyle(Theme.orange)
                        }
                    }
                }
            }
            .navigationTitle("Receipt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        receipt.amount = Double(amountText) ?? 0
                        receiptStore.update(receipt)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .keyboardDismissButton()
        }
    }
}

// MARK: - Receipt Detail View

struct ReceiptDetailView: View {
    let receipt: Receipt

    var body: some View {
        List {
            if let img = receipt.receiptImage {
                Section {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }

            Section("Details") {
                LabeledRow(label: "Store", value: receipt.storeName.isEmpty ? "—" : receipt.storeName)
                HStack {
                    Text("Amount").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Text("$\(receipt.amount, specifier: "%.2f")")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.orange)
                }
                LabeledRow(label: "Date", value: receipt.date.formatted(date: .long, time: .omitted))
                if !receipt.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Notes").font(.subheadline).foregroundStyle(.secondary)
                        Text(receipt.notes).font(.subheadline)
                    }
                }
            }
        }
        .navigationTitle("Receipt")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Bid Message Compose

struct BidMessageComposeView: UIViewControllerRepresentable {
    let recipient: String
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let vc = MFMessageComposeViewController()
        let cleaned = recipient.replacingOccurrences(of: "[^0-9+]", with: "", options: .regularExpression)
        vc.recipients = [cleaned]
        vc.messageComposeDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: MFMessageComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let parent: BidMessageComposeView
        init(_ parent: BidMessageComposeView) { self.parent = parent }
        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            parent.dismiss()
        }
    }
}

// MARK: - Camera Picker

struct CameraPickerView: UIViewControllerRepresentable {
    let onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPickerView
        init(_ parent: CameraPickerView) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onCapture(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

struct LabeledRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline)
        }
    }
}

struct LabeledPrice: View {
    let label: String
    let value: Double

    var body: some View {
        HStack {
            Text(label).font(.subheadline)
            Spacer()
            Text("$\(value, specifier: "%.2f")").font(.subheadline)
        }
    }
}

// MARK: - Bid Camera View

struct BidCameraView: UIViewControllerRepresentable {
    let onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: BidCameraView
        init(_ parent: BidCameraView) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onCapture(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Bid Scan Result Sheet

struct BidScanResultSheet: View {
    let result: BidPhotoScanner.ScanResult
    let selectedCategory: String
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var customerName: String
    @State private var showRawText = false

    init(result: BidPhotoScanner.ScanResult, selectedCategory: String, onDone: @escaping () -> Void) {
        self.result = result
        self.selectedCategory = selectedCategory
        self.onDone = onDone
        _customerName = State(initialValue: result.customerName.isEmpty ? result.vendor : result.customerName)
    }

    var body: some View {
        NavigationStack {
            List {
                // Header
                Section {
                    HStack {
                        Image(systemName: "camera.viewfinder")
                            .foregroundStyle(Theme.orange)
                            .font(.title2)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(result.items.count) items found")
                                .font(.headline)
                            if !result.vendor.isEmpty {
                                Text("From: \(result.vendor)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // Customer
                Section("Customer") {
                    TextField("Customer Name", text: $customerName)
                }

                // Line items
                if !result.items.isEmpty {
                    Section("Parts & Costs") {
                        ForEach(result.items) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                        .lineLimit(2)
                                    Text("\(formattedQty(item.quantity)) @ $\(item.unitPrice, specifier: item.unitPrice < 1 ? "%.3f" : "%.2f")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("$\(item.extendedPrice, specifier: "%.2f")")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                            }
                        }
                    }
                } else {
                    Section {
                        VStack(spacing: 16) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 44))
                                .foregroundStyle(.tertiary)
                            Text("No line items detected")
                                .foregroundStyle(.secondary)
                            Text("Try taking a clearer photo with better lighting")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    }
                }

                // Totals
                if result.total > 0 {
                    Section("Totals") {
                        if result.subtotal > 0 {
                            LabeledPrice(label: "Subtotal", value: result.subtotal)
                        }
                        if result.tax > 0 {
                            LabeledPrice(label: "Tax", value: result.tax)
                        }
                        HStack {
                            Text("Total")
                                .font(.headline)
                            Spacer()
                            Text("$\(result.total, specifier: "%.2f")")
                                .font(.headline)
                                .foregroundStyle(Theme.orange)
                        }
                    }
                }

                // Raw OCR text (toggle)
                Section {
                    Button {
                        withAnimation { showRawText.toggle() }
                    } label: {
                        HStack {
                            Image(systemName: "doc.plaintext")
                            Text(showRawText ? "Hide Raw Text" : "Show Raw Text")
                                .font(.subheadline)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .rotationEffect(.degrees(showRawText ? 90 : 0))
                        }
                        .foregroundStyle(.secondary)
                    }

                    if showRawText {
                        Text(result.rawText)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }

                // Save button
                if !result.items.isEmpty {
                    Section {
                        Button {
                            saveBid()
                        } label: {
                            HStack {
                                Spacer()
                                Image(systemName: "square.and.arrow.down")
                                    .foregroundStyle(.white)
                                Text("Save as Bid")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.white)
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(Theme.orange)
                    }
                }
            }
            .navigationTitle("Scan Results")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        onDone()
                        dismiss()
                    }
                }
            }
        }
    }

    private func saveBid() {
        let items = result.items.map {
            SavedLineItem(name: $0.name, quantity: $0.quantity, unitPrice: $0.unitPrice, extendedPrice: $0.extendedPrice)
        }

        let bid = SavedBid(
            id: UUID(), date: Date(),
            category: selectedCategory,
            fenceDescription: "\(selectedCategory) \u{2014} Scanned Bid",
            customerName: customerName,
            footage: 0,
            materialTotal: result.subtotal > 0 ? result.subtotal : result.total,
            laborTotal: 0,
            removalTotal: 0,
            grandTotal: result.total,
            itemsSummary: items
        )

        BidsStore.shared.save(bid)
        onDone()
        dismiss()
    }

    private func formattedQty(_ qty: Double) -> String {
        qty == qty.rounded() ? "\(Int(qty))" : String(format: "%.1f", qty)
    }
}

// MARK: - 811 Entry Sheet

struct EightOneOneSheet: View {
    let bid: SavedBid
    let onSave: (Date, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var callDate: Date
    @State private var ticketNumber: String

    init(bid: SavedBid, onSave: @escaping (Date, String) -> Void) {
        self.bid = bid
        self.onSave = onSave
        _callDate = State(initialValue: bid.eightOneOneDate ?? Date())
        _ticketNumber = State(initialValue: bid.eightOneOneTicket ?? "")
    }

    private var expirationDate: Date {
        Calendar.current.date(byAdding: .day, value: 21, to: callDate) ?? callDate
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "phone.badge.checkmark")
                            .font(.system(size: 36))
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("811 Utility Locate")
                                .font(.headline)
                            Text(bid.customerName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if !bid.customerAddress.isEmpty {
                                Text(bid.customerAddress)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Call Details") {
                    DatePicker("Date Called", selection: $callDate, displayedComponents: .date)
                    TextField("Ticket Number (optional)", text: $ticketNumber)
                        .keyboardType(.default)
                }

                Section("Timeline") {
                    HStack {
                        Text("3-Day Wait Ends")
                            .font(.subheadline)
                        Spacer()
                        let waitEnd = Calendar.current.date(byAdding: .day, value: 5, to: callDate) ?? callDate
                        Text(waitEnd.formatted(date: .abbreviated, time: .omitted))
                            .font(.subheadline)
                            .foregroundStyle(.blue)
                    }
                    HStack {
                        Text("Marks Expire")
                            .font(.subheadline)
                        Spacer()
                        Text(expirationDate.formatted(date: .abbreviated, time: .omitted))
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                    }
                    HStack {
                        Text("Renewal Needed By")
                            .font(.subheadline)
                        Spacer()
                        let renewBy = Calendar.current.date(byAdding: .hour, value: -24, to: expirationDate) ?? expirationDate
                        Text(renewBy.formatted(date: .abbreviated, time: .omitted))
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        onSave(callDate, ticketNumber)
                        dismiss()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Save")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Theme.orange)
                }
            }
            .navigationTitle("811 Call")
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
        }
    }
}

// MARK: - Assign Mileage To Bid Sheet

struct AssignMileageToBidSheet: View {
    let bidID: UUID
    let bidName: String
    @Environment(\.dismiss) private var dismiss
    @State private var mileageStore = MileageStore.shared
    private let mileageSettings = MileageSettings.shared

    /// Unassigned completed trips that can be assigned to this bid
    private var unassignedTrips: [MileageTrip] {
        mileageStore.trips.filter { !$0.isActive && $0.bidID == nil && $0.category == nil }
    }

    private let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        NavigationStack {
            List {
                if unassignedTrips.isEmpty {
                    Section {
                        HStack {
                            Spacer()
                            VStack(spacing: 8) {
                                Image(systemName: "car.fill")
                                    .font(.system(size: 28))
                                    .foregroundStyle(.tertiary)
                                Text("No unassigned trips")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Text("Complete a mileage trip first, then assign it here")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(.vertical, 20)
                            Spacer()
                        }
                    }
                } else {
                    Section {
                        ForEach(unassignedTrips) { trip in
                            Button {
                                mileageStore.assignTrip(trip.id, toBidID: bidID)
                            } label: {
                                HStack {
                                    Image(systemName: "location.fill")
                                        .foregroundStyle(Theme.orange)
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(String(format: "%.1f miles", trip.distanceMiles))
                                            .font(.subheadline)
                                            .fontWeight(.medium)
                                        if !trip.startAddress.isEmpty || !trip.endAddress.isEmpty {
                                            Text([trip.startAddress, trip.endAddress].filter { !$0.isEmpty }.joined(separator: " → "))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Text(dateFormatter.string(from: trip.startDate))
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                    Spacer()
                                    Text(String(format: "$%.2f", trip.distanceMiles * mileageSettings.irsRate))
                                        .font(.caption)
                                        .foregroundStyle(.green)
                                }
                            }
                            .tint(.primary)
                        }
                    } header: {
                        Text("Tap a trip to assign to \(bidName.isEmpty ? "this bid" : bidName)")
                    }
                }
            }
            .navigationTitle("Assign Mileage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Video Thumbnail View

struct VideoThumbnailView: View {
    let bid: SavedBid
    let fileName: String
    @State private var thumbnail: UIImage?

    var body: some View {
        Group {
            if let thumb = thumbnail {
                Image(uiImage: thumb)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.gray.opacity(0.3)
            }
        }
        .task {
            thumbnail = await bid.videoThumbnail(for: fileName)
        }
    }
}

// MARK: - Video Picker (Library)

struct VideoPickerView: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = ["public.movie"]
        picker.videoMaximumDuration = 300
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: VideoPickerView
        init(_ parent: VideoPickerView) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let url = info[.mediaURL] as? URL {
                parent.onPick(url)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Video Camera (Record)

struct VideoCameraView: UIViewControllerRepresentable {
    let onRecord: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = ["public.movie"]
        picker.videoMaximumDuration = 120
        picker.videoQuality = .typeMedium
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: VideoCameraView
        init(_ parent: VideoCameraView) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let url = info[.mediaURL] as? URL {
                parent.onRecord(url)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Video Player Full Screen

struct VideoPlayerFullScreen: View {
    let url: URL
    let onDismiss: () -> Void
    @State private var player: AVPlayer?

    var body: some View {
        NavigationStack {
            VideoPlayer(player: player)
                .ignoresSafeArea()
                .onAppear {
                    player = AVPlayer(url: url)
                    player?.play()
                }
                .onDisappear {
                    player?.pause()
                    player = nil
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { onDismiss() }
                            .foregroundStyle(.white)
                    }
                }
                .toolbarBackground(.hidden, for: .navigationBar)
        }
    }
}

#Preview {
    NavigationStack {
        PreviousBidsView()
    }
}
