import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit
import PDFKit
import Vision

// MARK: - OCR Extracted Item

struct ExtractedBidItem: Identifiable {
    let id = UUID()
    var name: String
    var quantity: Double
    var unitPrice: Double
    var extendedPrice: Double
    var matched: Bool = false
    var matchedPartID: String?
    var yourUnitPrice: Double = 0
}

// MARK: - Bid OCR Engine

enum BidOCREngine {
    static func extractItems(from image: UIImage, completion: @escaping ([ExtractedBidItem], String) -> Void) {
        guard let cgImage = image.cgImage else {
            completion([], "")
            return
        }

        let request = VNRecognizeTextRequest { request, error in
            guard let observations = request.results as? [VNRecognizedTextObservation] else {
                DispatchQueue.main.async { completion([], "") }
                return
            }

            var allLines: [String] = []
            for obs in observations {
                if let top = obs.topCandidates(1).first {
                    allLines.append(top.string)
                }
            }

            let rawText = allLines.joined(separator: "\n")
            let items = parseLineItems(from: allLines)
            DispatchQueue.main.async { completion(items, rawText) }
        }

        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        DispatchQueue.global(qos: .userInitiated).async {
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([request])
        }
    }

    private static func parseLineItems(from lines: [String]) -> [ExtractedBidItem] {
        var items: [ExtractedBidItem] = []

        // Patterns to match line items with quantities and prices
        // Common formats:
        // "Chain Link Mesh 50' roll   2   $125.00   $250.00"
        // "Terminal Post 2-3/8\"   4 ea   $45.00   $180.00"
        // "4x4x8 Post           10   $8.88   $88.80"

        let pricePattern = #"\$?\d{1,},?\d*\.?\d{0,2}"#

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            // Skip header/footer lines
            let lower = trimmed.lowercased()
            if lower.contains("estimate") && lower.contains("date") { continue }
            if lower.contains("subtotal") || lower.contains("sub total") { continue }
            if lower.contains("grand total") { continue }
            if lower.contains("sales tax") { continue }
            if lower.contains("labor") && !lower.contains("post") { continue }
            if lower.contains("total:") || lower.contains("total :") { continue }
            if lower.hasPrefix("page ") { continue }
            if lower.contains("phone") || lower.contains("email") || lower.contains("address") { continue }
            if lower.contains("invoice") || lower.contains("quote #") || lower.contains("bid #") { continue }

            // Find all dollar amounts or bare numbers that look like prices
            let regex = try? NSRegularExpression(pattern: pricePattern, options: [])
            let range = NSRange(trimmed.startIndex..., in: trimmed)
            let matches = regex?.matches(in: trimmed, options: [], range: range) ?? []

            guard matches.count >= 1 else { continue }

            // Extract price values
            var prices: [Double] = []
            for match in matches {
                if let r = Range(match.range, in: trimmed) {
                    var numStr = String(trimmed[r])
                    numStr = numStr.replacingOccurrences(of: "$", with: "")
                    numStr = numStr.replacingOccurrences(of: ",", with: "")
                    if let val = Double(numStr), val > 0 {
                        prices.append(val)
                    }
                }
            }

            guard !prices.isEmpty else { continue }

            // Try to extract a quantity - look for standalone integers
            let qtyRegex = try? NSRegularExpression(pattern: #"(?:^|\s)(\d{1,4})(?:\s|$|ea|pc|roll|bag|ft)"#, options: .caseInsensitive)
            var quantity: Double = 1
            if let qtyMatch = qtyRegex?.firstMatch(in: trimmed, options: [], range: range),
               let qtyRange = Range(qtyMatch.range(at: 1), in: trimmed),
               let qty = Double(trimmed[qtyRange]), qty > 0, qty < 10000 {
                quantity = qty
            }

            // Extract item name (text before the first price)
            var itemName = ""
            if let firstMatch = matches.first,
               let firstRange = Range(firstMatch.range, in: trimmed) {
                let beforePrice = trimmed[trimmed.startIndex..<firstRange.lowerBound]
                    .trimmingCharacters(in: .whitespaces)
                // Remove trailing quantity number
                let nameRegex = try? NSRegularExpression(pattern: #"\s+\d{1,4}\s*$"#, options: [])
                let nameNS = beforePrice as NSString
                if let nameMatch = nameRegex?.firstMatch(in: beforePrice, options: [], range: NSRange(location: 0, length: nameNS.length)) {
                    itemName = String(beforePrice[beforePrice.startIndex..<beforePrice.index(beforePrice.startIndex, offsetBy: nameMatch.range.location)])
                        .trimmingCharacters(in: .whitespaces)
                } else {
                    itemName = beforePrice
                }
            }

            guard !itemName.isEmpty, itemName.count >= 3 else { continue }

            // Determine unit price and extended price
            var unitPrice: Double
            var extPrice: Double

            if prices.count >= 2 {
                unitPrice = prices[prices.count - 2]
                extPrice = prices[prices.count - 1]
                // If ext matches unit * qty, great. Otherwise use last as ext.
                if abs(unitPrice * quantity - extPrice) > 1.0 && quantity == 1 {
                    // Maybe quantity is embedded differently
                    if extPrice > unitPrice && unitPrice > 0 {
                        let impliedQty = (extPrice / unitPrice).rounded()
                        if abs(impliedQty * unitPrice - extPrice) < 1.0 {
                            quantity = impliedQty
                        }
                    }
                }
            } else {
                extPrice = prices[0]
                unitPrice = quantity > 0 ? extPrice / quantity : extPrice
            }

            items.append(ExtractedBidItem(
                name: itemName,
                quantity: quantity,
                unitPrice: unitPrice,
                extendedPrice: extPrice
            ))
        }

        return items
    }

    /// Match extracted items against your price catalog
    static func matchPrices(items: inout [ExtractedBidItem], priceStore: PriceStore) {
        let allParts = priceStore.allParts()
        guard !allParts.isEmpty else { return }

        for i in items.indices {
            let itemLower = items[i].name.lowercased()
            var bestMatch: PricePart?
            var bestScore = 0

            for part in allParts {
                let partLower = part.name.lowercased()
                var score = 0

                // Check for keyword overlap
                let itemWords = Set(itemLower.split(separator: " ").map(String.init))
                let partWords = Set(partLower.split(separator: " ").map(String.init))
                let overlap = itemWords.intersection(partWords)
                score = overlap.count * 2

                // Bonus for key terms
                let keyTerms = ["mesh", "chain", "link", "post", "rail", "gate", "tension", "brace",
                               "dome", "loop", "cap", "bolt", "tie", "wire", "hog", "ring",
                               "picket", "pine", "cedar", "concrete", "nail", "hinge", "latch",
                               "terminal", "line", "walk", "double", "drive", "drop", "rod",
                               "4x4", "5x5", "6x6", "2x4", "2x6", "1x4"]
                for term in keyTerms {
                    if itemLower.contains(term) && partLower.contains(term) {
                        score += 3
                    }
                }

                // Height matching
                for h in ["4'", "5'", "6'", "8'"] {
                    if itemLower.contains(h) && partLower.contains(h) { score += 2 }
                }

                // Color matching
                if itemLower.contains("black") && partLower.contains("black") { score += 2 }
                if itemLower.contains("galv") && partLower.contains("galv") { score += 2 }

                if score > bestScore {
                    bestScore = score
                    bestMatch = part
                }
            }

            if bestScore >= 4, let match = bestMatch {
                items[i].matched = true
                items[i].matchedPartID = match.id
                items[i].yourUnitPrice = match.price
            }
        }
    }
}

// MARK: - Compare Bid View

struct CompareBidView: View {
    @State private var competitorImage: UIImage?
    @State private var competitorLabel = "Competitor"
    @State private var showSourcePicker = false
    @State private var showPhotoPicker = false
    @State private var showFilePicker = false
    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?

    @State private var isProcessing = false
    @State private var extractedItems: [ExtractedBidItem] = []
    @State private var rawOCRText = ""
    @State private var showResults = false
    @State private var showRawText = false
    @State private var marginPercent: Double = AppSettings.shared.defaultMarginPercent
    @State private var marginText: String = String(format: "%.0f", AppSettings.shared.defaultMarginPercent)

    private let settings = AppSettings.shared
    private let priceStore = PriceStore.shared

    var body: some View {
        List {
            Section {
                HStack {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.title2)
                        .foregroundStyle(Theme.orange)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Compare Quotes")
                            .font(.headline)
                        Text("Scan a competitor's bid to see your pricing for the same materials")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Competitor's Quote") {
                TextField("Competitor Name", text: $competitorLabel)

                Button {
                    showSourcePicker = true
                } label: {
                    HStack {
                        if competitorImage != nil {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text("Quote Uploaded")
                                .foregroundStyle(.primary)
                        } else {
                            Image(systemName: "camera.fill")
                                .foregroundStyle(Theme.orange)
                            Text("Upload or Scan Quote")
                                .foregroundStyle(Theme.orange)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }

                if let img = competitorImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }

            if competitorImage != nil {
                Section {
                    Button {
                        runOCR()
                    } label: {
                        HStack {
                            Spacer()
                            if isProcessing {
                                ProgressView()
                                    .padding(.trailing, 8)
                                Text("Scanning...")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.white)
                            } else {
                                Image(systemName: "text.viewfinder")
                                    .foregroundStyle(.white)
                                Text("Scan & Compare")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.white)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Theme.orange)
                    .disabled(isProcessing)
                }
            }

            if !extractedItems.isEmpty {
                Section("Extracted Line Items") {
                    ForEach($extractedItems) { $item in
                        ExtractedItemRow(item: $item, priceStore: priceStore)
                    }
                    .onDelete { indexSet in
                        extractedItems.remove(atOffsets: indexSet)
                    }

                    Button {
                        extractedItems.append(ExtractedBidItem(
                            name: "", quantity: 1, unitPrice: 0, extendedPrice: 0
                        ))
                    } label: {
                        HStack {
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(.green)
                            Text("Add Item Manually")
                                .font(.subheadline)
                        }
                    }
                }

                // Price Comparison Summary
                Section("Their Price") {
                    let theirMaterialTotal = extractedItems.reduce(0.0) { $0 + $1.extendedPrice }
                    HStack {
                        Text("Material Subtotal")
                            .font(.subheadline)
                        Spacer()
                        Text("$\(theirMaterialTotal, specifier: "%.2f")")
                            .font(.subheadline)
                            .fontWeight(.medium)
                    }
                }

                Section("Your Price") {
                    let _ = extractedItems.reduce(0.0) { $0 + ($0 >= 0 ? $1.yourUnitPrice * $1.quantity : 0) }
                    let actualYourMaterial = extractedItems.reduce(0.0) { $0 + $1.yourUnitPrice * $1.quantity }
                    let taxAmount = actualYourMaterial * (settings.taxRate / 100.0)
                    let marginAmount = actualYourMaterial * (marginPercent / 100.0)
                    let _ = extractedItems.reduce(0.0) { total, item in
                        let lower = item.name.lowercased()
                        if lower.contains("gate") { return total }
                        if lower.contains("concrete") { return total }
                        if lower.contains("bolt") || lower.contains("tie") || lower.contains("hog") || lower.contains("nail") || lower.contains("screw") { return total }
                        return total
                    }

                    HStack {
                        Text("Material Subtotal")
                            .font(.subheadline)
                        Spacer()
                        Text("$\(actualYourMaterial, specifier: "%.2f")")
                            .font(.subheadline)
                            .fontWeight(.medium)
                    }

                    HStack {
                        Text("Sales Tax (\(settings.taxRate, specifier: "%.2f")%)")
                            .font(.subheadline)
                        Spacer()
                        Text("$\(taxAmount, specifier: "%.2f")")
                            .font(.subheadline)
                    }

                    HStack {
                        Text("Margin")
                            .font(.subheadline)
                        Spacer()
                        HStack(spacing: 2) {
                            TextField("30", text: $marginText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 50)
                                .font(.subheadline)
                                .onChange(of: marginText) { _, newVal in
                                    if let val = Double(newVal) {
                                        marginPercent = val
                                    }
                                }
                            Text("%")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Text("$\(marginAmount, specifier: "%.2f")")
                            .font(.subheadline)
                            .frame(width: 80, alignment: .trailing)
                    }

                    let yourTotal = actualYourMaterial + taxAmount + marginAmount

                    HStack {
                        Text("Your Total")
                            .font(.headline)
                        Spacer()
                        Text("$\(yourTotal, specifier: "%.2f")")
                            .font(.headline)
                            .foregroundStyle(Theme.orange)
                    }
                }

                Section {
                    Button {
                        showResults = true
                    } label: {
                        HStack {
                            Spacer()
                            Image(systemName: "doc.richtext")
                                .foregroundStyle(.white)
                            Text("View Full Comparison")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Color.blue)
                }

                Section {
                    Button {
                        showRawText.toggle()
                    } label: {
                        HStack {
                            Image(systemName: "text.quote")
                            Text(showRawText ? "Hide OCR Text" : "Show Raw OCR Text")
                                .font(.subheadline)
                        }
                    }

                    if showRawText {
                        Text(rawOCRText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .keyboardDismissButton()
        .navigationTitle("Compare Bids")
        .navigationBarTitleDisplayMode(.inline)
        .hamburgerMenu()
        .confirmationDialog("Upload Quote", isPresented: $showSourcePicker) {
            Button("Take Photo") { showCamera = true }
            Button("Choose from Library") { showPhotoPicker = true }
            Button("Upload PDF") { showFilePicker = true }
            Button("Cancel", role: .cancel) {}
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, newItem in
            if let newItem {
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        competitorImage = img
                        extractedItems = []
                        rawOCRText = ""
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CompareCameraView { image in
                competitorImage = image
                extractedItems = []
                rawOCRText = ""
            }
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.pdf, .image]) { result in
            if case .success(let url) = result {
                guard url.startAccessingSecurityScopedResource() else { return }
                defer { url.stopAccessingSecurityScopedResource() }

                if url.pathExtension.lowercased() == "pdf" {
                    competitorImage = renderPDFToImage(url: url)
                } else if let data = try? Data(contentsOf: url),
                          let img = UIImage(data: data) {
                    competitorImage = img
                }
                extractedItems = []
                rawOCRText = ""
            }
        }
        .navigationDestination(isPresented: $showResults) {
            BidComparisonResultView(
                competitorImage: competitorImage ?? UIImage(),
                competitorName: competitorLabel.isEmpty ? "Competitor" : competitorLabel,
                extractedItems: extractedItems,
                settings: settings
            )
        }
    }

    private func runOCR() {
        guard let image = competitorImage else { return }
        isProcessing = true
        BidOCREngine.extractItems(from: image) { items, rawText in
            extractedItems = items
            rawOCRText = rawText
            BidOCREngine.matchPrices(items: &extractedItems, priceStore: priceStore)
            isProcessing = false
        }
    }

    private func renderPDFToImage(url: URL) -> UIImage? {
        guard let doc = PDFDocument(url: url),
              let page = doc.page(at: 0) else { return nil }
        let bounds = page.bounds(for: .mediaBox)
        let scale: CGFloat = 2.0
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.cgContext.translateBy(x: 0, y: size.height)
            ctx.cgContext.scaleBy(x: scale, y: -scale)
            page.draw(with: .mediaBox, to: ctx.cgContext)
        }
    }
}

// MARK: - Camera Picker

struct CompareCameraView: UIViewControllerRepresentable {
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
        let parent: CompareCameraView
        init(_ parent: CompareCameraView) { self.parent = parent }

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

// MARK: - Extracted Item Row

struct ExtractedItemRow: View {
    @Binding var item: ExtractedBidItem
    let priceStore: PriceStore

    @State private var showPartPicker = false
    @State private var isEditing = false
    @State private var editQty = ""
    @State private var editTheirPrice = ""
    @State private var editYourPrice = ""
    @State private var editName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Item name
            HStack {
                if item.matched {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.caption)
                } else {
                    Image(systemName: "questionmark.circle")
                        .foregroundStyle(.orange)
                        .font(.caption)
                }

                if isEditing {
                    TextField("Item name", text: $editName)
                        .font(.subheadline)
                        .fontWeight(.medium)
                } else {
                    Text(item.name.isEmpty ? "Unknown Item" : item.name)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .lineLimit(2)
                }

                Spacer()

                Button {
                    if isEditing {
                        // Save edits
                        item.name = editName
                        item.quantity = Double(editQty) ?? item.quantity
                        item.unitPrice = Double(editTheirPrice) ?? item.unitPrice
                        item.yourUnitPrice = Double(editYourPrice) ?? item.yourUnitPrice
                        item.extendedPrice = item.unitPrice * item.quantity
                        if item.yourUnitPrice > 0 { item.matched = true }
                        isEditing = false
                    } else {
                        // Start editing
                        editName = item.name
                        editQty = String(format: "%.0f", item.quantity)
                        editTheirPrice = String(format: "%.2f", item.unitPrice)
                        editYourPrice = item.yourUnitPrice > 0 ? String(format: "%.2f", item.yourUnitPrice) : ""
                        isEditing = true
                    }
                } label: {
                    Image(systemName: isEditing ? "checkmark.circle.fill" : "pencil.circle")
                        .foregroundStyle(isEditing ? .green : Theme.orange)
                        .font(.body)
                }
            }

            if isEditing {
                // Editable fields
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Qty")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        TextField("0", text: $editQty)
                            .keyboardType(.decimalPad)
                            .font(.caption)
                            .fontWeight(.medium)
                            .frame(width: 40)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(Color(.systemGray6))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Their $/ea")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 2) {
                            Text("$")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("0.00", text: $editTheirPrice)
                                .keyboardType(.decimalPad)
                                .font(.caption)
                                .fontWeight(.medium)
                                .frame(width: 60)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your $/ea")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 2) {
                            Text("$")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("0.00", text: $editYourPrice)
                                .keyboardType(.decimalPad)
                                .font(.caption)
                                .fontWeight(.medium)
                                .frame(width: 60)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
            } else {
                // Display mode
                HStack(spacing: 16) {
                    HStack(spacing: 4) {
                        Text("Qty:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(Int(item.quantity))")
                            .font(.caption)
                            .fontWeight(.medium)
                    }
                    HStack(spacing: 4) {
                        Text("Their:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("$\(item.unitPrice, specifier: "%.2f")")
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundStyle(.red)
                    }
                    HStack(spacing: 4) {
                        Text("Yours:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if item.yourUnitPrice > 0 {
                            Text("$\(item.yourUnitPrice, specifier: "%.2f")")
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundStyle(.green)
                        } else {
                            Text("—")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }

            // Match button
            Button {
                showPartPicker = true
            } label: {
                Text(item.matched ? "Change Match" : "Match to Your Part")
                    .font(.caption2)
                    .foregroundStyle(Theme.orange)
            }
        }
        .padding(.vertical, 2)
        .sheet(isPresented: $showPartPicker) {
            PartMatcherSheet(item: $item, priceStore: priceStore)
        }
    }
}

// MARK: - Part Matcher Sheet

struct PartMatcherSheet: View {
    @Binding var item: ExtractedBidItem
    let priceStore: PriceStore
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    var filteredParts: [PricePart] {
        let all = priceStore.allParts()
        if searchText.isEmpty { return all }
        let lower = searchText.lowercased()
        return all.filter {
            $0.name.lowercased().contains(lower) || $0.category.lowercased().contains(lower)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        item.matched = false
                        item.matchedPartID = nil
                        item.yourUnitPrice = 0
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: "xmark.circle")
                                .foregroundStyle(.red)
                            Text("No Match")
                                .foregroundStyle(.primary)
                        }
                    }
                }

                Section("Your Parts") {
                    ForEach(filteredParts) { part in
                        Button {
                            item.matched = true
                            item.matchedPartID = part.id
                            item.yourUnitPrice = part.price
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(part.name)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                    Text(part.category)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("$\(part.price, specifier: "%.2f")")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundStyle(Theme.orange)
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search parts")
            .navigationTitle("Match: \(item.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Comparison Result View

struct BidComparisonResultView: View {
    let competitorImage: UIImage
    let competitorName: String
    let extractedItems: [ExtractedBidItem]
    let settings: AppSettings

    @State private var showShareSheet = false
    @State private var pdfURL: URL?
    @State private var marginPercent: Double
    @State private var marginText: String

    init(competitorImage: UIImage, competitorName: String, extractedItems: [ExtractedBidItem], settings: AppSettings) {
        self.competitorImage = competitorImage
        self.competitorName = competitorName
        self.extractedItems = extractedItems
        self.settings = settings
        let margin = settings.defaultMarginPercent
        _marginPercent = State(initialValue: margin)
        _marginText = State(initialValue: String(format: "%.0f", margin))
    }

    private var theirTotal: Double {
        extractedItems.reduce(0) { $0 + $1.extendedPrice }
    }

    private var yourMaterialSubtotal: Double {
        extractedItems.reduce(0) { $0 + $1.yourUnitPrice * $1.quantity }
    }

    private var yourTax: Double {
        yourMaterialSubtotal * (settings.taxRate / 100.0)
    }

    private var yourMargin: Double {
        yourMaterialSubtotal * (marginPercent / 100.0)
    }

    private var yourTotal: Double {
        yourMaterialSubtotal + yourTax + yourMargin
    }

    private var savings: Double {
        theirTotal - yourTotal
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image("IntegrityLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 50)

                Text("Quote Comparison")
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundStyle(Theme.orange)

                // Summary cards
                HStack(spacing: 12) {
                    SummaryCard(
                        title: competitorName,
                        amount: theirTotal,
                        color: .red,
                        icon: "building.2"
                    )
                    SummaryCard(
                        title: "Your Price",
                        amount: yourTotal,
                        color: Theme.orange,
                        icon: "shield.checkered"
                    )
                }
                .padding(.horizontal)

                if savings > 0 {
                    HStack {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(.green)
                        Text("You save $\(savings, specifier: "%.2f")")
                            .font(.headline)
                            .foregroundStyle(.green)
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 20)
                    .background(Color.green.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                } else if savings < 0 {
                    HStack {
                        Image(systemName: "arrow.up.circle.fill")
                            .foregroundStyle(.red)
                        Text("$\(abs(savings), specifier: "%.2f") higher than competitor")
                            .font(.headline)
                            .foregroundStyle(.red)
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 20)
                    .background(Color.red.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                // Line item comparison
                VStack(spacing: 0) {
                    // Header
                    HStack {
                        Text("Item")
                            .font(.caption)
                            .fontWeight(.bold)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("Qty")
                            .font(.caption)
                            .fontWeight(.bold)
                            .frame(width: 30)
                        Text("Their $")
                            .font(.caption)
                            .fontWeight(.bold)
                            .frame(width: 60, alignment: .trailing)
                        Text("Your $")
                            .font(.caption)
                            .fontWeight(.bold)
                            .frame(width: 60, alignment: .trailing)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.orange.opacity(0.15))

                    ForEach(extractedItems) { item in
                        HStack {
                            Text(item.name)
                                .font(.caption)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(Int(item.quantity))")
                                .font(.caption)
                                .frame(width: 30)
                            Text("$\(item.extendedPrice, specifier: "%.2f")")
                                .font(.caption)
                                .frame(width: 60, alignment: .trailing)
                                .foregroundStyle(.red)
                            Text("$\(item.yourUnitPrice * item.quantity, specifier: "%.2f")")
                                .font(.caption)
                                .frame(width: 60, alignment: .trailing)
                                .foregroundStyle(item.yourUnitPrice > 0 ? .green : .secondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        Divider().padding(.horizontal, 12)
                    }

                    // Totals
                    Divider().frame(height: 2).background(Theme.orange)

                    HStack {
                        Text("Materials")
                            .font(.caption)
                            .fontWeight(.bold)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("")
                            .frame(width: 30)
                        Text("$\(theirTotal, specifier: "%.2f")")
                            .font(.caption)
                            .fontWeight(.bold)
                            .frame(width: 60, alignment: .trailing)
                        Text("$\(yourMaterialSubtotal, specifier: "%.2f")")
                            .font(.caption)
                            .fontWeight(.bold)
                            .frame(width: 60, alignment: .trailing)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)

                    HStack {
                        Text("Sales Tax (\(settings.taxRate, specifier: "%.2f")%)")
                            .font(.caption)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Spacer()
                        Text("$\(yourTax, specifier: "%.2f")")
                            .font(.caption)
                            .frame(width: 60, alignment: .trailing)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)

                    HStack {
                        Text("Margin")
                            .font(.caption)
                        HStack(spacing: 2) {
                            TextField("30", text: $marginText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 40)
                                .font(.caption)
                                .onChange(of: marginText) { _, newVal in
                                    if let val = Double(newVal) {
                                        marginPercent = val
                                    }
                                }
                            Text("%")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("$\(yourMargin, specifier: "%.2f")")
                            .font(.caption)
                            .frame(width: 60, alignment: .trailing)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)

                    Divider().frame(height: 2).background(Theme.orange)

                    HStack {
                        Text("YOUR TOTAL")
                            .font(.subheadline)
                            .fontWeight(.bold)
                        Spacer()
                        Text("$\(yourTotal, specifier: "%.2f")")
                            .font(.title3)
                            .fontWeight(.bold)
                            .foregroundStyle(Theme.orange)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal)

                // Share button
                Button {
                    pdfURL = BidComparisonPDFRenderer.renderToFile(
                        competitorName: competitorName,
                        items: extractedItems,
                        settings: settings,
                        marginOverride: marginPercent
                    )
                    if pdfURL != nil { showShareSheet = true }
                } label: {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                        Text("Share / Print Comparison")
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.blue)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal)
            }
            .padding(.vertical)
        }
        .background(Theme.background)
        .navigationTitle("Comparison")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showShareSheet) {
            if let pdfURL {
                ShareSheet(items: [pdfURL])
            }
        }
    }
}

private struct SummaryCard: View {
    let title: String
    let amount: Double
    let color: Color
    let icon: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text("$\(amount, specifier: "%.2f")")
                .font(.title3)
                .fontWeight(.bold)
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Comparison PDF Renderer

enum BidComparisonPDFRenderer {
    static func renderToFile(
        competitorName: String,
        items: [ExtractedBidItem],
        settings: AppSettings,
        marginOverride: Double? = nil
    ) -> URL? {
        let data = render(competitorName: competitorName, items: items, settings: settings, marginOverride: marginOverride)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Integrity_Bid_Comparison.pdf")
        do {
            try data.write(to: url)
            return url
        } catch { return nil }
    }

    static func render(
        competitorName: String,
        items: [ExtractedBidItem],
        settings: AppSettings,
        marginOverride: Double? = nil
    ) -> Data {
        let pageW: CGFloat = 612
        let pageH: CGFloat = 792
        let margin: CGFloat = 40
        let contentW = pageW - margin * 2
        let orange = UIColor(red: 0.93, green: 0.55, blue: 0.14, alpha: 1.0)

        let format = UIGraphicsPDFRendererFormat()
        let renderer = UIGraphicsPDFRenderer(
            bounds: CGRect(x: 0, y: 0, width: pageW, height: pageH),
            format: format
        )

        let theirTotal = items.reduce(0.0) { $0 + $1.extendedPrice }
        let yourMaterial = items.reduce(0.0) { $0 + $1.yourUnitPrice * $1.quantity }
        let yourTax = yourMaterial * (settings.taxRate / 100.0)
        let marginPct = marginOverride ?? settings.defaultMarginPercent
        let yourMargin = yourMaterial * (marginPct / 100.0)
        let yourTotal = yourMaterial + yourTax + yourMargin

        return renderer.pdfData { ctx in
            ctx.beginPage()
            var y: CGFloat = margin

            // Logo
            if let logo = UIImage(named: "IntegrityLogo") {
                let logoH: CGFloat = 50
                let logoW = logo.size.width / logo.size.height * logoH
                logo.draw(in: CGRect(x: (pageW - logoW) / 2, y: y, width: logoW, height: logoH))
                y += logoH + 6
            }

            // Title
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 18), .foregroundColor: orange
            ]
            let title = "Bid Comparison: \(competitorName) vs \(CompanyInfo.name)"
            let titleSize = (title as NSString).size(withAttributes: titleAttrs)
            (title as NSString).draw(
                at: CGPoint(x: (pageW - titleSize.width) / 2, y: y),
                withAttributes: titleAttrs
            )
            y += titleSize.height + 4

            // Date
            let dateFmt = DateFormatter()
            dateFmt.dateStyle = .long
            let dateStr = dateFmt.string(from: Date())
            let dateAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.gray
            ]
            let dateSize = (dateStr as NSString).size(withAttributes: dateAttrs)
            (dateStr as NSString).draw(
                at: CGPoint(x: (pageW - dateSize.width) / 2, y: y),
                withAttributes: dateAttrs
            )
            y += dateSize.height + 8

            drawHLine(at: y, x: margin, width: contentW, color: orange, thickness: 2)
            y += 12

            // Table header
            let headerAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 9), .foregroundColor: UIColor.white
            ]
            let headerRect = CGRect(x: margin, y: y, width: contentW, height: 20)
            orange.setFill()
            UIBezierPath(roundedRect: headerRect, cornerRadius: 4).fill()

            let cols: [(String, CGFloat, CGFloat)] = [
                ("Item", margin + 4, 220),
                ("Qty", margin + 228, 30),
                ("Their $", margin + 262, 70),
                ("Your $", margin + 336, 70),
                ("Diff", margin + 410, 60),
            ]
            for (text, x, _) in cols {
                (text as NSString).draw(at: CGPoint(x: x, y: y + 4), withAttributes: headerAttrs)
            }
            y += 24

            // Table rows
            let rowAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 8), .foregroundColor: UIColor.darkGray
            ]
            let boldRowAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 8), .foregroundColor: UIColor.darkGray
            ]

            for (idx, item) in items.enumerated() {
                if y + 16 > pageH - 80 {
                    ctx.beginPage()
                    y = margin
                }

                if idx % 2 == 0 {
                    UIColor(white: 0.96, alpha: 1).setFill()
                    UIRectFill(CGRect(x: margin, y: y, width: contentW, height: 16))
                }

                let theirExt = item.extendedPrice
                let yourExt = item.yourUnitPrice * item.quantity
                let diff = theirExt - yourExt

                (item.name as NSString).draw(
                    in: CGRect(x: margin + 4, y: y + 2, width: 220, height: 14),
                    withAttributes: rowAttrs
                )
                ("\(Int(item.quantity))" as NSString).draw(
                    at: CGPoint(x: margin + 228, y: y + 2), withAttributes: rowAttrs
                )
                (String(format: "$%.2f", theirExt) as NSString).draw(
                    at: CGPoint(x: margin + 262, y: y + 2), withAttributes: rowAttrs
                )
                (String(format: "$%.2f", yourExt) as NSString).draw(
                    at: CGPoint(x: margin + 336, y: y + 2), withAttributes: rowAttrs
                )

                let diffColor = diff > 0 ? UIColor.systemGreen : (diff < 0 ? UIColor.systemRed : UIColor.gray)
                let diffAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 8), .foregroundColor: diffColor
                ]
                let diffStr = diff >= 0 ? String(format: "-$%.2f", diff) : String(format: "+$%.2f", abs(diff))
                (diffStr as NSString).draw(at: CGPoint(x: margin + 410, y: y + 2), withAttributes: diffAttrs)

                y += 16
            }

            y += 8
            drawHLine(at: y, x: margin, width: contentW, color: orange, thickness: 1)
            y += 8

            // Summary
            let summaryItems: [(String, String)] = [
                ("Their Material Total:", String(format: "$%.2f", theirTotal)),
                ("Your Material Subtotal:", String(format: "$%.2f", yourMaterial)),
                ("Sales Tax (\(String(format: "%.2f", settings.taxRate))%):", String(format: "$%.2f", yourTax)),
                ("Margin (\(String(format: "%.0f", marginPct))%):", String(format: "$%.2f", yourMargin)),
            ]

            for (label, value) in summaryItems {
                if y + 16 > pageH - 60 {
                    ctx.beginPage()
                    y = margin
                }
                (label as NSString).draw(at: CGPoint(x: margin + 4, y: y), withAttributes: rowAttrs)
                (value as NSString).draw(at: CGPoint(x: margin + 336, y: y), withAttributes: boldRowAttrs)
                y += 16
            }

            y += 4
            drawHLine(at: y, x: margin, width: contentW, color: orange, thickness: 2)
            y += 8

            let totalLabel = "YOUR TOTAL:"
            let totalLabelAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 14), .foregroundColor: UIColor.darkGray
            ]
            (totalLabel as NSString).draw(at: CGPoint(x: margin + 4, y: y), withAttributes: totalLabelAttrs)

            let totalValueAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 16), .foregroundColor: orange
            ]
            let totalStr = String(format: "$%.2f", yourTotal)
            let totalSize = (totalStr as NSString).size(withAttributes: totalValueAttrs)
            (totalStr as NSString).draw(
                at: CGPoint(x: margin + contentW - totalSize.width - 4, y: y),
                withAttributes: totalValueAttrs
            )

            // Footer
            let footerY = pageH - 40
            drawHLine(at: footerY, x: margin, width: contentW, color: UIColor.lightGray, thickness: 0.5)
            let footerAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.italicSystemFont(ofSize: 9), .foregroundColor: UIColor.gray
            ]
            let footer = CompanyInfo.fullName
            let footerSize = (footer as NSString).size(withAttributes: footerAttrs)
            (footer as NSString).draw(
                at: CGPoint(x: (pageW - footerSize.width) / 2, y: footerY + 8),
                withAttributes: footerAttrs
            )
        }
    }

    private static func drawHLine(at y: CGFloat, x: CGFloat, width: CGFloat, color: UIColor, thickness: CGFloat) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: x, y: y))
        path.addLine(to: CGPoint(x: x + width, y: y))
        color.setStroke()
        path.lineWidth = thickness
        path.stroke()
    }
}

#Preview {
    NavigationStack {
        CompareBidView()
    }
}
