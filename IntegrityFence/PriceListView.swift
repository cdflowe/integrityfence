import SwiftUI
import UniformTypeIdentifiers

struct PriceListView: View {
    @State private var priceStore = PriceStore.shared
    @State private var docStore = UploadedDocStore.shared
    @State private var customTypeStore = CustomFenceTypeStore.shared
    @State private var selectedTab = "chainlink"
    @State private var showFilePicker = false
    @State private var importResult: ImportResult?
    @State private var showImportPreview = false
    private let auth = AuthManager.shared

    /// Only show categories that have types loaded from the price document
    private var docCategories: [String] {
        let cats = Set(customTypeStore.types.map(\.category))
        return Array(cats).sorted()
    }

    private var hasDoc: Bool {
        !docStore.priceLists.isEmpty
    }

    /// All categories to show — only from the uploaded doc
    private var allCategories: [(label: String, tag: String, icon: String, color: Color)] {
        var cats: [(String, String, String, Color)] = []
        // Chain Link and Wood only show if prices exist from the doc
        if hasDoc && priceStore.hasPrices {
            cats.append(("Chain Link", "chainlink", "circle.grid.cross.fill", .green))
            cats.append(("Wood", "wood", "tree.fill", .orange))
        }
        for cat in docCategories {
            let ft = customTypeStore.types.first(where: { $0.category == cat })
            cats.append((cat, "doc_\(cat)", ft?.icon ?? "square.dashed", ft?.color ?? .purple))
        }
        return cats
    }

    var body: some View {
        VStack(spacing: 0) {
            if !hasDoc {
                Spacer()
                VStack(spacing: 16) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 52))
                        .foregroundStyle(.tertiary)
                    Text("No Price Sheet Uploaded")
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundStyle(.secondary)
                    Text("Upload your price sheet to see parts and prices here.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                    Button {
                        showFilePicker = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "square.and.arrow.up.fill")
                            Text("Upload Price Sheet")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(Theme.orange)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                Spacer()
            } else {
                // Tab selector — only shows categories from the doc
                if !allCategories.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 0) {
                            ForEach(allCategories, id: \.tag) { cat in
                                tabButton(cat.label, tag: cat.tag, icon: cat.icon, color: cat.color)
                            }
                        }
                        .padding(.horizontal)
                    }
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                }

                if selectedTab == "chainlink" {
                    ChainLinkPriceListView(priceStore: priceStore)
                } else if selectedTab == "wood" {
                    WoodPriceListView(priceStore: priceStore)
                } else if selectedTab.hasPrefix("doc_") {
                    let cat = String(selectedTab.dropFirst("doc_".count))
                    CustomTypePriceListView(category: cat, store: customTypeStore)
                }
            }
        }
        .navigationTitle(auth.canViewCosts ? "Prices" : "Parts List")
        .navigationBarTitleDisplayMode(.inline)
        .hamburgerMenu()
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: [
                UTType(filenameExtension: "xlsx") ?? .data,
                UTType(filenameExtension: "xls") ?? .data,
                .commaSeparatedText,
                .pdf
            ]
        ) { result in
            if case .success(let url) = result {
                let parsed = PriceImporter.parse(url: url)
                if !parsed.prices.isEmpty {
                    importResult = parsed
                    showImportPreview = true
                }
                _ = StorageManager.shared.savePriceList(from: url)
            }
        }
        .sheet(isPresented: $showImportPreview) {
            if let importResult {
                ImportPreviewSheet(result: importResult, priceStore: priceStore) {
                    showImportPreview = false
                }
            }
        }
        .onAppear {
            // Default to first available tab
            if let first = allCategories.first {
                selectedTab = first.tag
            }
        }
    }

    @ViewBuilder
    private func tabButton(_ label: String, tag: String, icon: String, color: Color) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { selectedTab = tag }
        } label: {
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: 11))
                    Text(label)
                        .font(.caption)
                        .fontWeight(selectedTab == tag ? .bold : .medium)
                }
                .foregroundStyle(selectedTab == tag ? color : .secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)

                Rectangle()
                    .fill(selectedTab == tag ? color : Color.clear)
                    .frame(height: 2)
            }
        }
    }
}

// MARK: - Custom Type Price List View

struct CustomTypePriceListView: View {
    let category: String
    @Bindable var store: CustomFenceTypeStore
    private let auth = AuthManager.shared

    private var typesInCategory: [CustomFenceType] {
        store.types.filter { $0.category == category }
    }

    var body: some View {
        Form {
            ForEach(typesInCategory) { ftype in
                Section {
                    if !ftype.postPartID.isEmpty || ftype.postPrice > 0 {
                        editablePriceRow("Post", partID: ftype.postPartID, typeID: ftype.id, field: "post")
                    }
                    if !ftype.railPartID.isEmpty || ftype.railPrice > 0 {
                        editablePriceRow("Rail", partID: ftype.railPartID, typeID: ftype.id, field: "rail")
                    }
                    if !ftype.picketPartID.isEmpty || ftype.picketPrice > 0 {
                        let label = ftype.picketStyle == .panel ? "Panel" : "Picket"
                        editablePriceRow(label, partID: ftype.picketPartID, typeID: ftype.id, field: "picket")
                    }
                    if !ftype.postCapPartID.isEmpty || ftype.postCapPrice > 0 {
                        editablePriceRow("Post Cap", partID: ftype.postCapPartID, typeID: ftype.id, field: "postCap")
                    }
                    if !ftype.bracketPartID.isEmpty || ftype.bracketPrice > 0 {
                        editablePriceRow("Bracket Set", partID: ftype.bracketPartID, typeID: ftype.id, field: "bracket")
                    }
                    if !ftype.walkGatePartID.isEmpty || ftype.walkGatePrice > 0 {
                        editablePriceRow("Walk Gate", partID: ftype.walkGatePartID, typeID: ftype.id, field: "walkGate")
                    }
                    if !ftype.doubleGatePartID.isEmpty || ftype.doubleGatePrice > 0 {
                        editablePriceRow("Double Gate", partID: ftype.doubleGatePartID, typeID: ftype.id, field: "doubleGate")
                    }
                    if !ftype.gateHingePartID.isEmpty || ftype.gateHingePrice > 0 {
                        editablePriceRow("Gate Hinge Set", partID: ftype.gateHingePartID, typeID: ftype.id, field: "gateHinge")
                    }
                    if !ftype.gateLatchPartID.isEmpty || ftype.gateLatchPrice > 0 {
                        editablePriceRow("Gate Latch", partID: ftype.gateLatchPartID, typeID: ftype.id, field: "gateLatch")
                    }

                    // Editable labor rate
                    EditableDocPriceRow(label: "Labor Rate ($/ft)", partID: "", value: ftype.laborRatePerFoot) { newVal in
                        if let idx = store.types.firstIndex(where: { $0.id == ftype.id }) {
                            store.types[idx].laborRatePerFoot = newVal
                            store.update(store.types[idx])
                        }
                    }

                    // Concrete info
                    HStack {
                        Text("Concrete Per Post")
                            .font(.subheadline)
                        Spacer()
                        Text("\(String(format: "%.1f", ftype.concretePerPost)) bags")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    HStack(spacing: 6) {
                        Image(systemName: ftype.icon)
                            .font(.caption)
                            .foregroundStyle(ftype.color)
                        Text(ftype.displayName)
                    }
                }
            }

            if typesInCategory.isEmpty {
                Section {
                    VStack(spacing: 16) {
                        Image(systemName: "square.dashed")
                            .font(.system(size: 44))
                            .foregroundStyle(.tertiary)
                        Text("No \(category) types configured")
                            .foregroundStyle(.secondary)
                        Text("Upload a price sheet with a \(category) BOM to add types")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
            }

            // Refresh button
            if !typesInCategory.isEmpty {
                Section {
                    Button {
                        store.refreshPricesFromStore()
                    } label: {
                        HStack {
                            Spacer()
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text("Refresh Prices from Price List")
                                .fontWeight(.medium)
                            Spacer()
                        }
                        .font(.subheadline)
                        .foregroundStyle(Theme.orange)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func editablePriceRow(_ label: String, partID: String, typeID: UUID, field: String) -> some View {
        let currentPrice = priceForField(typeID: typeID, field: field)
        EditableDocPriceRow(label: label, partID: partID, value: currentPrice) { newVal in
            updatePrice(typeID: typeID, field: field, value: newVal)
        }
    }

    private func priceForField(typeID: UUID, field: String) -> Double {
        guard let ftype = store.types.first(where: { $0.id == typeID }) else { return 0 }
        switch field {
        case "post": return ftype.postPrice
        case "rail": return ftype.railPrice
        case "picket": return ftype.picketPrice
        case "postCap": return ftype.postCapPrice
        case "bracket": return ftype.bracketPrice
        case "walkGate": return ftype.walkGatePrice
        case "doubleGate": return ftype.doubleGatePrice
        case "gateHinge": return ftype.gateHingePrice
        case "gateLatch": return ftype.gateLatchPrice
        default: return 0
        }
    }

    private func updatePrice(typeID: UUID, field: String, value: Double) {
        guard let idx = store.types.firstIndex(where: { $0.id == typeID }) else { return }
        switch field {
        case "post": store.types[idx].postPrice = value
        case "rail": store.types[idx].railPrice = value
        case "picket": store.types[idx].picketPrice = value
        case "postCap": store.types[idx].postCapPrice = value
        case "bracket": store.types[idx].bracketPrice = value
        case "walkGate": store.types[idx].walkGatePrice = value
        case "doubleGate": store.types[idx].doubleGatePrice = value
        case "gateHinge": store.types[idx].gateHingePrice = value
        case "gateLatch": store.types[idx].gateLatchPrice = value
        default: break
        }
        store.update(store.types[idx])
    }
}

// MARK: - Editable Price Row for Document Types

struct EditableDocPriceRow: View {
    let label: String
    let partID: String
    let value: Double
    let onUpdate: (Double) -> Void
    @State private var text: String = ""
    @FocusState private var focused: Bool
    private let auth = AuthManager.shared

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.subheadline)
                if !partID.isEmpty {
                    Text(partID)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
            if auth.canViewCosts {
                HStack(spacing: 2) {
                    Text("$")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                    TextField("0.00", text: $text)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.subheadline)
                        .frame(width: 80)
                        .focused($focused)
                        .onChange(of: focused) { _, isFocused in
                            if !isFocused, let newVal = Double(text) {
                                onUpdate(newVal)
                            }
                        }
                }
            }
        }
        .onAppear { text = formatPrice(value) }
        .onChange(of: value) { _, newVal in text = formatPrice(newVal) }
    }

    private func formatPrice(_ val: Double) -> String {
        if val == 0 { return "" }
        return val < 1 ? String(format: "%.3f", val) : String(format: "%.2f", val)
    }
}

struct ManageDocumentsSheet: View {
    @Bindable var docStore: UploadedDocStore
    let docType: UploadedDocument.DocType
    let priceStore: PriceStore
    @Environment(\.dismiss) private var dismiss

    private var title: String {
        docType == .priceList ? "Price Lists" : "Sale Orders"
    }

    private var docs: [UploadedDocument] {
        docType == .priceList ? docStore.priceLists : docStore.saleOrders
    }

    var body: some View {
        NavigationStack {
            List {
                if docs.isEmpty {
                    Section {
                        VStack(spacing: 16) {
                            Image(systemName: docType == .priceList ? "doc.text" : "doc.text.magnifyingglass")
                                .font(.system(size: 44))
                                .foregroundStyle(.tertiary)
                            Text("No \(title.lowercased()) uploaded")
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    }
                } else {
                    Section("\(docs.count) \(title)") {
                        ForEach(docs) { doc in
                            HStack {
                                Image(systemName: docType == .priceList ? "doc.text.fill" : "doc.richtext")
                                    .foregroundStyle(docType == .priceList ? Theme.orange : .blue)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(doc.name)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                    Text(doc.detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(doc.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                Spacer()
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    removeDocument(doc)
                                } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                            }
                        }
                    }

                    if docType == .priceList {
                        Section {
                            Button(role: .destructive) {
                                removeAllPriceLists()
                            } label: {
                                HStack {
                                    Spacer()
                                    Text("Remove All & Reset Prices")
                                        .fontWeight(.semibold)
                                    Spacer()
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Manage \(title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func removeDocument(_ doc: UploadedDocument) {
        if doc.type == .priceList {
            let parts = doc.detail.components(separatedBy: " ")
            if let heightStr = parts.first, let height = FenceHeight.allCases.first(where: { $0.label == heightStr }) {
                let colorStr = parts.dropFirst().joined(separator: " ")
                if let color = ChainLinkColor.allCases.first(where: { $0.rawValue == colorStr }) {
                    priceStore.resetChainLink(height: height, color: color)
                }
            }
            deleteStorageFiles(in: StorageManager.shared.priceLists, matching: doc.name)
        } else if doc.type == .saleOrder {
            if let bid = BidsStore.shared.bids.first(where: { $0.customerName == doc.name && $0.fenceDescription.contains("Sale Order") }) {
                BidsStore.shared.delete(bid)
            }
            deleteStorageFiles(in: StorageManager.shared.saleOrders, matching: doc.name)
        }
        docStore.delete(doc)
    }

    private func deleteStorageFiles(in folder: URL?, matching name: String) {
        guard let folder else { return }
        let files = StorageManager.shared.filesIn(subfolder: folder)
        for file in files where file.lastPathComponent.contains(name) {
            StorageManager.shared.deleteFile(at: file)
        }
    }

    private func removeAllPriceLists() {
        for doc in docStore.priceLists {
            removeDocument(doc)
        }
        priceStore.resetAllPrices()
        // Remove document fence types when price docs are cleared
        CustomFenceTypeStore.shared.deleteAll()
    }
}

struct ManagePriceUploadSheet: View {
    @Bindable var docStore: UploadedDocStore
    @Bindable var priceStore: PriceStore
    var onPricesApplied: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showFilePicker = false
    @State private var importResult: ImportResult?
    @State private var showImportPreview = false

    var body: some View {
        NavigationStack {
            List {
                // Upload button
                Section {
                    Button {
                        showFilePicker = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "square.and.arrow.up.fill")
                                .foregroundStyle(.green)
                                .font(.title3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Upload Price File")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.primary)
                                Text("Excel, CSV, or PDF price list")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                }

                // Existing uploads
                let docs = docStore.priceLists
                if docs.isEmpty {
                    Section {
                        VStack(spacing: 16) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 44))
                                .foregroundStyle(.tertiary)
                            Text("No price lists uploaded")
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    }
                } else {
                    Section("\(docs.count) Price \(docs.count == 1 ? "List" : "Lists")") {
                        ForEach(docs) { doc in
                            HStack {
                                Image(systemName: "doc.text.fill")
                                    .foregroundStyle(Theme.orange)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(doc.name)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                    Text(doc.detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(doc.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                Spacer()
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    docStore.delete(doc)
                                    if docStore.priceLists.isEmpty {
                                        priceStore.resetAllPrices()
                                    }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }

                    Section {
                        Button(role: .destructive) {
                            for doc in docStore.priceLists {
                                docStore.delete(doc)
                            }
                            priceStore.resetAllPrices()
                            CustomFenceTypeStore.shared.deleteAll()
                        } label: {
                            HStack {
                                Spacer()
                                Text("Remove All & Reset Prices")
                                    .fontWeight(.semibold)
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle("Manage Price Lists")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showFilePicker,
                allowedContentTypes: [
                    UTType(filenameExtension: "xlsx") ?? .data,
                    UTType(filenameExtension: "xls") ?? .data,
                    .commaSeparatedText,
                    .pdf
                ]
            ) { result in
                if case .success(let url) = result {
                    let parsed = PriceImporter.parse(url: url)
                    if !parsed.prices.isEmpty {
                        importResult = parsed
                        showImportPreview = true
                    }
                    _ = StorageManager.shared.savePriceList(from: url)
                }
            }
            .sheet(isPresented: $showImportPreview) {
                if let importResult {
                    ImportPreviewSheet(result: importResult, priceStore: priceStore) {
                        showImportPreview = false
                        dismiss()
                        onPricesApplied()
                    }
                }
            }
        }
    }
}

struct SaleOrderImportSheet: View {
    let result: BidImportResult
    let docStore: UploadedDocStore
    let onSave: (SavedBid) -> Void

    @State private var category: FenceCategory = .chainLink
    @State private var chainHeight: FenceHeight = .four
    @State private var woodStyle: WoodFenceStyle = .cedarPrivacy6
    @State private var customerName: String
    @Environment(\.dismiss) private var dismiss

    init(result: BidImportResult, docStore: UploadedDocStore, onSave: @escaping (SavedBid) -> Void) {
        self.result = result
        self.docStore = docStore
        self.onSave = onSave
        _customerName = State(initialValue: result.customerName)
    }

    private var selectedCategory: String {
        category == .chainLink ? "\(chainHeight.label) Chain Link" : woodStyle.rawValue
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Image(systemName: "doc.richtext")
                            .foregroundStyle(.blue)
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

                Section("Details") {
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
                    HStack {
                        Text("Total").font(.headline)
                        Spacer()
                        Text("$\(result.grandTotal, specifier: "%.2f")")
                            .font(.headline)
                            .foregroundStyle(.blue)
                    }
                }

                Section {
                    Button {
                        let bid = SavedBid(
                            id: UUID(), date: Date(), category: selectedCategory,
                            fenceDescription: "\(selectedCategory) — Sale Order",
                            customerName: customerName, footage: 0,
                            materialTotal: result.salesTotal + result.taxTotal,
                            laborTotal: 0, removalTotal: 0,
                            grandTotal: result.grandTotal,
                            itemsSummary: result.items
                        )
                        onSave(bid)
                        let doc = UploadedDocument(
                            name: customerName.isEmpty ? "Sale Order" : customerName,
                            type: .saleOrder,
                            detail: "\(selectedCategory) — $\(String(format: "%.2f", result.grandTotal))"
                        )
                        docStore.add(doc)
                        dismiss()
                    } label: {
                        HStack {
                            Spacer()
                            Image(systemName: "square.and.arrow.down").foregroundStyle(.white)
                            Text("Save Sale Order").fontWeight(.semibold).foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Color.blue)
                }
            }
            .navigationTitle("Import Sale Order")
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

// MARK: - Web scraping views removed for App Store compliance

struct _Placeholder_DO_NOT_USE: View {
    @Bindable var store: WebsiteStore
    @Binding var showAddWebsite: Bool
    @State private var priceStore = PriceStore.shared
    @State private var comparisonStore = ComparisonStore.shared
    @State private var expandedPart: String?
    @State private var isBulkFetching = false
    @State private var bulkProgress = 0
    @State private var bulkTotal = 0

    private var parts: [PricePart] {
        priceStore.allParts()
    }

    private var groupedParts: [(category: String, parts: [PricePart])] {
        let grouped = Dictionary(grouping: parts, by: \.category)
        let order = ["4' Galvanized", "4' Black", "5' Galvanized", "5' Black", "6' Galvanized", "6' Black", "Wood"]
        return order.compactMap { cat in
            guard let items = grouped[cat] else { return nil }
            return (category: cat, parts: items)
        }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Button {
                        showAddWebsite = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.circle.fill")
                            Text("Add Website")
                                .fontWeight(.semibold)
                        }
                        .font(.caption)
                        .foregroundStyle(Theme.orange)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if !store.websites.isEmpty {
                        Text("\(store.websites.count) site\(store.websites.count == 1 ? "" : "s")")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                ForEach(store.websites) { site in
                    HStack {
                        if let url = site.url {
                            Link(destination: url) {
                                HStack(spacing: 6) {
                                    Image(systemName: "globe")
                                        .font(.caption)
                                        .foregroundStyle(.blue)
                                    Text(site.name)
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                }
                            }
                        }
                        Spacer()
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            store.delete(site)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }

            if !parts.isEmpty && !store.websites.isEmpty {
                Section {
                    Button {
                        bulkFetchAll()
                    } label: {
                        HStack {
                            Spacer()
                            if isBulkFetching {
                                ProgressView()
                                    .scaleEffect(0.8)
                                    .padding(.trailing, 6)
                                Text("Fetching \(bulkProgress)/\(bulkTotal)…")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.white)
                            } else {
                                Image(systemName: "arrow.down.circle.fill")
                                    .foregroundStyle(.white)
                                Text("Fetch All Prices")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.white)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(isBulkFetching ? Color.gray : Color.blue)
                    .disabled(isBulkFetching)
                }
            }

            if parts.isEmpty {
                Section {
                    VStack(spacing: 16) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 44))
                            .foregroundStyle(.tertiary)
                        Text("No prices uploaded yet")
                            .foregroundStyle(.secondary)
                        Text("Upload a price list to see your parts and compare prices online")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
            } else if store.websites.isEmpty {
                Section {
                    VStack(spacing: 16) {
                        Image(systemName: "globe")
                            .font(.system(size: 44))
                            .foregroundStyle(.tertiary)
                        Text("Add supplier websites to compare prices")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
            } else {
                ForEach(groupedParts, id: \.category) { group in
                    Section(group.category) {
                        ForEach(group.parts) { part in
                            PartCompareRow(
                                part: part,
                                websites: store.websites,
                                comparisonStore: comparisonStore,
                                isExpanded: expandedPart == part.id,
                                onToggle: {
                                    withAnimation {
                                        expandedPart = expandedPart == part.id ? nil : part.id
                                    }
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    private func bulkFetchAll() {
        let allParts = parts
        let websites = store.websites
        guard !allParts.isEmpty, !websites.isEmpty else { return }

        isBulkFetching = true
        bulkProgress = 0
        bulkTotal = allParts.count * websites.count

        Task {
            for part in allParts {
                for site in websites {
                    // Skip if already has a price
                    if comparisonStore.price(forPart: part.id, website: site.id.uuidString) != nil {
                        await MainActor.run { bulkProgress += 1 }
                        continue
                    }
                    let results = [ScrapedProduct]() // Web scraping removed
                    if let best = results.first {
                        await MainActor.run {
                            comparisonStore.setPrice(best.price, forPart: part.id, website: site.id.uuidString)
                        }
                    }
                    await MainActor.run { bulkProgress += 1 }
                    // Small delay to avoid rate limiting
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
            await MainActor.run {
                isBulkFetching = false
            }
        }
    }
}

struct PartCompareRow: View {
    let part: PricePart
    let websites: [SupplierWebsite]
    @Bindable var comparisonStore: ComparisonStore
    let isExpanded: Bool
    let onToggle: () -> Void

    private var websitePrices: [(site: SupplierWebsite, price: Double?)] {
        websites.map { site in
            (site: site, price: comparisonStore.price(forPart: part.id, website: site.id.uuidString))
        }
    }

    private var lowestWebsitePrice: Double? {
        websitePrices.compactMap(\.price).min()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(part.name)
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundStyle(.primary)
                        Text("Your price: $\(part.price, specifier: formatSpec(part.price))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let lowest = lowestWebsitePrice {
                        savingsLabel(lowest)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(spacing: 8) {
                    ForEach(websites) { site in
                        WebsitePriceEntry(
                            site: site,
                            partID: part.id,
                            partName: part.name,
                            comparisonStore: comparisonStore
                        )
                    }
                }
                .padding(.top, 10)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func savingsLabel(_ webPrice: Double) -> some View {
        let diff = webPrice - part.price
        if abs(diff) < 0.005 {
            Text("Same")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.gray.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 4))
        } else if diff > 0 {
            Text("Save $\(diff, specifier: "%.2f")")
                .font(.caption2)
                .fontWeight(.medium)
                .foregroundStyle(.green)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.green.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 4))
        } else {
            Text("+$\(abs(diff), specifier: "%.2f")")
                .font(.caption2)
                .fontWeight(.medium)
                .foregroundStyle(.red)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.red.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
    }

    private func formatSpec(_ val: Double) -> String {
        val < 1 ? "%.3f" : "%.2f"
    }
}

struct WebsitePriceEntry: View {
    let site: SupplierWebsite
    let partID: String
    let partName: String
    @Bindable var comparisonStore: ComparisonStore
    @State private var isFetching = false
    @State private var fetchResults: [ScrapedProduct] = []
    @State private var showResults = false

    private var existingPrice: Double? {
        comparisonStore.price(forPart: partID, website: site.id.uuidString)
    }

    private var searchURL: URL? {
        guard let base = site.url,
              var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        let query = partName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? partName
        if comps.host?.contains("homedepot") == true {
            comps.path = "/s/\(query)"
        } else if comps.host?.contains("lowes") == true {
            comps.path = "/search"
            comps.queryItems = [URLQueryItem(name: "searchTerm", value: partName)]
        } else {
            comps.path = ""
            comps.queryItems = [URLQueryItem(name: "q", value: partName)]
        }
        return comps.url
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text(site.name)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer()

                if let price = existingPrice {
                    Text("$\(price, specifier: price < 1 ? "%.3f" : "%.2f")")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.blue)
                } else {
                    Text("—")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Button {
                    fetchPrice()
                } label: {
                    if isFetching {
                        ProgressView()
                            .scaleEffect(0.7)
                            .frame(width: 22, height: 22)
                    } else {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.callout)
                            .foregroundStyle(.blue)
                    }
                }
                .buttonStyle(.plain)
                .disabled(isFetching)

                if let url = searchURL {
                    Link(destination: url) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption)
                            .foregroundStyle(.blue)
                    }
                }
            }

            if showResults && !fetchResults.isEmpty {
                VStack(spacing: 4) {
                    ForEach(fetchResults) { product in
                        Button {
                            applyPrice(product.price)
                            showResults = false
                        } label: {
                            HStack(spacing: 6) {
                                Text(product.name)
                                    .font(.caption2)
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                Text("$\(product.price, specifier: product.price < 1 ? "%.3f" : "%.2f")")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.blue)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(Color.blue.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 22)
            }
        }
    }

    private func fetchPrice() {
        isFetching = true
        showResults = false
        Task {
            let results = [ScrapedProduct]() // Web scraping removed
            await MainActor.run {
                isFetching = false
                if results.isEmpty {
                    fetchResults = []
                } else if results.count == 1 {
                    applyPrice(results[0].price)
                } else {
                    fetchResults = results
                    showResults = true
                }
            }
        }
    }

    private func applyPrice(_ price: Double) {
        comparisonStore.setPrice(price, forPart: partID, website: site.id.uuidString)
    }
}

struct AddWebsiteSheet: View {
    let store: WebsiteStore
    @State private var name = ""
    @State private var urlString = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Website Details") {
                    TextField("Name (e.g. Home Depot)", text: $name)
                    TextField("URL (e.g. homedepot.com)", text: $urlString)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section {
                    Button {
                        store.add(name: name, url: urlString)
                        dismiss()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Add Website")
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
            .navigationTitle("Add Website")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty &&
        !urlString.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

struct ImportPreviewSheet: View {
    let result: ImportResult
    let priceStore: PriceStore
    let docStore: UploadedDocStore
    let onDismiss: () -> Void
    @State private var selectedHeight: FenceHeight
    @State private var selectedColor: ChainLinkColor

    init(result: ImportResult, priceStore: PriceStore, docStore: UploadedDocStore = .shared, onDismiss: @escaping () -> Void) {
        self.result = result
        self.priceStore = priceStore
        self.docStore = docStore
        self.onDismiss = onDismiss
        _selectedHeight = State(initialValue: result.detectedHeight ?? .four)
        _selectedColor = State(initialValue: result.detectedColor ?? .galvanized)
    }

    var body: some View {
        NavigationStack {
            List {
                // Summary header
                Section {
                    HStack {
                        Image(systemName: result.isTemplateImport ? "tablecells.badge.ellipsis" : "doc.text.magnifyingglass")
                            .foregroundStyle(Theme.orange)
                            .font(.title2)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(result.prices.count) items found")
                                .font(.headline)
                            Text("\(result.matchedCount) matched to price fields")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if result.isTemplateImport {
                                Text("Template import updates wood & chain link prices")
                                    .font(.caption2)
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                }

                // Template imports: show settings that will be updated
                if result.isTemplateImport {
                    if !result.laborRates.isEmpty || result.taxRate != nil || result.removalRate != nil || result.laborMinimum != nil {
                        Section("Settings Updates") {
                            if let tax = result.taxRate {
                                HStack {
                                    Text("Tax Rate")
                                        .font(.subheadline)
                                    Spacer()
                                    Text("\(tax, specifier: "%.2f")%")
                                        .font(.subheadline)
                                        .foregroundStyle(.green)
                                }
                            }
                            if let removal = result.removalRate {
                                HStack {
                                    Text("Removal Rate")
                                        .font(.subheadline)
                                    Spacer()
                                    Text("$\(removal, specifier: "%.2f")/ft")
                                        .font(.subheadline)
                                        .foregroundStyle(.green)
                                }
                            }
                            if let min = result.laborMinimum {
                                HStack {
                                    Text("Labor Minimum")
                                        .font(.subheadline)
                                    Spacer()
                                    Text("$\(min, specifier: "%.0f")")
                                        .font(.subheadline)
                                        .foregroundStyle(.green)
                                }
                            }
                            ForEach(Array(result.laborRates.keys.sorted()), id: \.self) { key in
                                if let rate = result.laborRates[key] {
                                    HStack {
                                        Text(key)
                                            .font(.caption)
                                        Spacer()
                                        Text("$\(rate, specifier: "%.2f")/ft")
                                            .font(.caption)
                                            .foregroundStyle(.green)
                                    }
                                }
                            }
                        }
                    }

                    // Template: show by category
                    let categories = Dictionary(grouping: result.prices) { $0.category ?? "Other" }
                    ForEach(Array(categories.keys.sorted()), id: \.self) { category in
                        Section(category) {
                            ForEach(categories[category] ?? []) { item in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.description)
                                            .font(.subheadline)
                                            .fontWeight(.medium)
                                        if let pid = item.partID {
                                            Text(pid)
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                    Spacer()
                                    Text("$\(item.unitPrice, specifier: "%.2f")")
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.orange)
                                }
                            }
                        }
                    }
                } else {
                    // Legacy PDF import: chain link height/color picker
                    Section("Apply To") {
                        Picker("Height", selection: $selectedHeight) {
                            ForEach(FenceHeight.allCases) { h in
                                Text(h.label).tag(h)
                            }
                        }
                        Picker("Color", selection: $selectedColor) {
                            ForEach(ChainLinkColor.allCases) { c in
                                Text(c.rawValue).tag(c)
                            }
                        }
                    }

                    Section("Matched Prices") {
                        ForEach(result.prices.filter { $0.field != nil }) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.field?.rawValue ?? "")
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                    Text(item.description)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                Spacer()
                                Text("$\(item.unitPrice, specifier: "%.4f")")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.orange)
                            }
                        }
                    }

                    if result.prices.contains(where: { $0.field == nil }) {
                        Section("Unmatched Items") {
                            ForEach(result.prices.filter { $0.field == nil }) { item in
                                HStack {
                                    Text(item.description)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                    Spacer()
                                    Text("$\(item.unitPrice, specifier: "%.4f")")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                }

                // Apply button
                Section {
                    Button {
                        if result.isTemplateImport {
                            PriceImporter.applyTemplate(result, to: priceStore)
                            let doc = UploadedDocument(
                                name: "Price Template — \(result.prices.count) parts",
                                type: .priceList,
                                detail: "Wood + Chain Link + Labor"
                            )
                            docStore.add(doc)
                        } else {
                            var adjusted = result
                            adjusted.detectedHeight = selectedHeight
                            adjusted.detectedColor = selectedColor
                            PriceImporter.apply(adjusted, to: priceStore)
                            let doc = UploadedDocument(
                                name: "Price List — \(result.matchedCount) items",
                                type: .priceList,
                                detail: "\(selectedHeight.label) \(selectedColor.rawValue)"
                            )
                            docStore.add(doc)
                        }

                        // Refresh custom fence type prices now that PriceStore is updated
                        CustomFenceTypeStore.shared.refreshPricesFromStore()

                        onDismiss()
                    } label: {
                        HStack {
                            Spacer()
                            Text(result.isTemplateImport ? "Update All Prices" : "Apply Prices")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Theme.orange)
                    .disabled(result.matchedCount == 0)
                }
            }
            .navigationTitle(result.isTemplateImport ? "Import Template" : "Import Prices")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { onDismiss() }
                }
            }
        }
    }
}

struct ChainLinkPriceListView: View {
    @Bindable var priceStore: PriceStore
    @State private var selectedHeight: FenceHeight = .four
    @State private var selectedColor: ChainLinkColor = .galvanized
    @State private var editingPrices: ChainLinkPriceSet?
    @State private var customStore = CustomPartStore.shared

    var body: some View {
        Form {
            Section {
                Picker("Height", selection: $selectedHeight) {
                    ForEach(FenceHeight.allCases) { h in
                        Text(h.label).tag(h)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Color", selection: $selectedColor) {
                    ForEach(ChainLinkColor.allCases) { c in
                        Text(c.rawValue).tag(c)
                    }
                }
                .pickerStyle(.segmented)
            }
            .onChange(of: selectedHeight) { _, _ in loadPrices() }
            .onChange(of: selectedColor) { _, _ in loadPrices() }

            Section {
                PriceRow(label: "Mesh (50' roll)", value: binding(\.meshPerRoll))
                PriceRow(label: "Top Rail (21')", value: binding(\.topRailPerStick))
                PriceRow(label: "Tension Wire (500')", value: binding(\.tensionWire))
                ForEach(customStore.parts(forSection: "Mesh & Rail", fenceType: "chainLink")) { part in
                    CustomPartRow(part: part, store: customStore)
                }
            } header: {
                SectionHeaderWithAdd(title: "Mesh & Rail", section: "Mesh & Rail", fenceType: "chainLink", store: customStore)
            }

            Section {
                PriceRow(label: "Terminal Post 2-3/8\"", value: binding(\.terminalPost))
                PriceRow(label: "Line Post 1-5/8\"", value: binding(\.linePost))
                ForEach(customStore.parts(forSection: "Posts", fenceType: "chainLink")) { part in
                    CustomPartRow(part: part, store: customStore)
                }
            } header: {
                SectionHeaderWithAdd(title: "Posts", section: "Posts", fenceType: "chainLink", store: customStore)
            }

            Section {
                PriceRow(label: "Tension Bar", value: binding(\.tensionBar))
                PriceRow(label: "Tension Band", value: binding(\.tensionBand))
                PriceRow(label: "Brace Band", value: binding(\.braceBand))
                PriceRow(label: "Rail End", value: binding(\.railEnd))
                PriceRow(label: "Dome Cap", value: binding(\.domeCap))
                PriceRow(label: "Loop Cap", value: binding(\.loopCap))
                PriceRow(label: "Carriage Bolt", value: binding(\.carriageBolt))
                PriceRow(label: "Tie Wire", value: binding(\.tieWire))
                PriceRow(label: "Hog Rings (500)", value: binding(\.hogRings))
                ForEach(customStore.parts(forSection: "Hardware", fenceType: "chainLink")) { part in
                    CustomPartRow(part: part, store: customStore)
                }
            } header: {
                SectionHeaderWithAdd(title: "Hardware", section: "Hardware", fenceType: "chainLink", store: customStore)
            }

            Section {
                PriceRow(label: "Walk Gate", value: binding(\.walkGate))
                PriceRow(label: "Walk Gate Hardware", value: binding(\.walkGateHardware))
                PriceRow(label: "Double Drive Gate", value: binding(\.ddGate))
                PriceRow(label: "DD Gate Hardware", value: binding(\.ddGateHardware))
                PriceRow(label: "Drop Rod", value: binding(\.dropRod))
                ForEach(customStore.parts(forSection: "Gates", fenceType: "chainLink")) { part in
                    CustomPartRow(part: part, store: customStore)
                }
            } header: {
                SectionHeaderWithAdd(title: "Gates", section: "Gates", fenceType: "chainLink", store: customStore)
            }

            Section {
                PriceRow(label: "Walk Gate Swing In", value: binding(\.walkGateSwingIn))
                PriceRow(label: "Walk Gate Swing Out", value: binding(\.walkGateSwingOut))
                PriceRow(label: "DD Gate Swing In", value: binding(\.ddGateSwingIn))
                PriceRow(label: "DD Gate Swing Out", value: binding(\.ddGateSwingOut))
            } header: {
                Text("Gate Swing Direction")
            } footer: {
                Text("Optional pricing for swing-direction-specific hardware. Leave at $0 if not applicable.")
            }
        }
        .onAppear { loadPrices() }
        .onChange(of: priceStore.chainLink) { _, _ in loadPrices() }
        .scrollDismissesKeyboard(.interactively)
        .keyboardDismissButton()
    }

    private func loadPrices() {
        editingPrices = priceStore.chainLinkPrices(height: selectedHeight, color: selectedColor)
    }

    private func binding(_ keyPath: WritableKeyPath<ChainLinkPriceSet, Double>) -> Binding<Double> {
        Binding(
            get: { editingPrices?[keyPath: keyPath] ?? 0 },
            set: { newValue in
                editingPrices?[keyPath: keyPath] = newValue
                if let prices = editingPrices {
                    priceStore.setChainLinkPrices(prices, height: selectedHeight, color: selectedColor)
                }
            }
        )
    }
}

struct WoodPriceListView: View {
    @Bindable var priceStore: PriceStore
    @State private var customStore = CustomPartStore.shared

    private let woodSections = ["Pickets", "Rails", "Posts", "Fasteners", "Gate Hardware", "Cap & Trim", "Concrete"]

    var body: some View {
        Form {
            Section {
                PriceRow(label: "6' Pine Picket", value: woodBinding(\.pinePicket6))
                PriceRow(label: "6' Cedar Picket", value: woodBinding(\.cedarPicket6))
                PriceRow(label: "8' Pine Picket", value: woodBinding(\.pinePicket8))
                PriceRow(label: "8' Cedar Picket", value: woodBinding(\.cedarPicket8))
                ForEach(customStore.parts(forSection: "Pickets", fenceType: "wood")) { part in
                    CustomPartRow(part: part, store: customStore)
                }
            } header: {
                SectionHeaderWithAdd(title: "Pickets", section: "Pickets", fenceType: "wood", store: customStore)
            }

            Section {
                PriceRow(label: "Pine 2x4x8", value: woodBinding(\.pineRail))
                PriceRow(label: "Cedar 2x4x8", value: woodBinding(\.cedarRail8))
                PriceRow(label: "Cedar 2x4x10", value: woodBinding(\.cedarRail10))
                ForEach(customStore.parts(forSection: "Rails", fenceType: "wood")) { part in
                    CustomPartRow(part: part, store: customStore)
                }
            } header: {
                SectionHeaderWithAdd(title: "Rails", section: "Rails", fenceType: "wood", store: customStore)
            }

            Section {
                PriceRow(label: "4x4x8", value: woodBinding(\.post4x4x8))
                PriceRow(label: "5x5x8", value: woodBinding(\.post5x5x8))
                PriceRow(label: "4x4x12", value: woodBinding(\.post4x4x12))
                PriceRow(label: "6x6x12", value: woodBinding(\.post6x6x12))
                ForEach(customStore.parts(forSection: "Posts", fenceType: "wood")) { part in
                    CustomPartRow(part: part, store: customStore)
                }
            } header: {
                SectionHeaderWithAdd(title: "Posts", section: "Posts", fenceType: "wood", store: customStore)
            }

            Section {
                PriceRow(label: "1-3/4\" Nail", value: woodBinding(\.nail175))
                PriceRow(label: "3\" Nail", value: woodBinding(\.nail3))
                PriceRow(label: "Lag Screw", value: woodBinding(\.lagScrew))
                ForEach(customStore.parts(forSection: "Fasteners", fenceType: "wood")) { part in
                    CustomPartRow(part: part, store: customStore)
                }
            } header: {
                SectionHeaderWithAdd(title: "Fasteners", section: "Fasteners", fenceType: "wood", store: customStore)
            }

            Section {
                PriceRow(label: "Hinge Set", value: woodBinding(\.hingeSet))
                PriceRow(label: "Latch Kit", value: woodBinding(\.latch))
                PriceRow(label: "Drop Rod", value: woodBinding(\.dropRod))
                ForEach(customStore.parts(forSection: "Gate Hardware", fenceType: "wood")) { part in
                    CustomPartRow(part: part, store: customStore)
                }
            } header: {
                SectionHeaderWithAdd(title: "Gate Hardware", section: "Gate Hardware", fenceType: "wood", store: customStore)
            }

            Section {
                PriceRow(label: "Single Gate Swing In", value: woodBinding(\.singleGateSwingIn))
                PriceRow(label: "Single Gate Swing Out", value: woodBinding(\.singleGateSwingOut))
                PriceRow(label: "Double Gate Swing In", value: woodBinding(\.doubleGateSwingIn))
                PriceRow(label: "Double Gate Swing Out", value: woodBinding(\.doubleGateSwingOut))
            } header: {
                Text("Gate Swing Direction")
            } footer: {
                Text("Optional pricing for swing-direction-specific hardware. Leave at $0 if not applicable.")
            }

            Section {
                PriceRow(label: "Cedar 2x6x16 Cap", value: woodBinding(\.cedarCap2x6x16))
                PriceRow(label: "Cedar 1x4x8 Trim", value: woodBinding(\.cedarTrim1x4))
                PriceRow(label: "Deck Screws (per lb)", value: woodBinding(\.deckScrewsPerLb))
                ForEach(customStore.parts(forSection: "Cap & Trim", fenceType: "wood")) { part in
                    CustomPartRow(part: part, store: customStore)
                }
            } header: {
                SectionHeaderWithAdd(title: "Cap & Trim", section: "Cap & Trim", fenceType: "wood", store: customStore)
            }

            Section {
                PriceRow(label: "80 lb Bag", value: woodBinding(\.concrete80lb))
                ForEach(customStore.parts(forSection: "Concrete", fenceType: "wood")) { part in
                    CustomPartRow(part: part, store: customStore)
                }
            } header: {
                SectionHeaderWithAdd(title: "Concrete", section: "Concrete", fenceType: "wood", store: customStore)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .keyboardDismissButton()
    }

    private func woodBinding(_ keyPath: WritableKeyPath<WoodPriceSet, Double>) -> Binding<Double> {
        Binding(
            get: { priceStore.wood[keyPath: keyPath] },
            set: { newValue in
                priceStore.wood[keyPath: keyPath] = newValue
                priceStore.saveWood()
            }
        )
    }
}

struct PriceRow: View {
    let label: String
    @Binding var value: Double
    @State private var text: String = ""
    @FocusState private var focused: Bool
    private let auth = AuthManager.shared

    var body: some View {
        HStack {
            Text(label)
                .font(.subheadline)
            Spacer()
            if auth.canViewCosts {
                HStack(spacing: 2) {
                    Text("$")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                    TextField("0.00", text: $text)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.subheadline)
                        .frame(width: 80)
                        .focused($focused)
                        .onChange(of: focused) { _, isFocused in
                            if !isFocused, let newVal = Double(text) {
                                value = newVal
                            }
                        }
                }
            }
        }
        .onAppear { text = formatPrice(value) }
        .onChange(of: value) { _, newVal in text = formatPrice(newVal) }
    }

    private func formatPrice(_ val: Double) -> String {
        if val < 1 {
            return String(format: "%.3f", val)
        }
        return String(format: "%.2f", val)
    }
}

// MARK: - Custom Part Views

struct CustomPartRow: View {
    let part: CustomPart
    let store: CustomPartStore
    @State private var priceText: String = ""
    @FocusState private var focused: Bool
    private let auth = AuthManager.shared

    var body: some View {
        HStack {
            Text(part.name)
                .font(.subheadline)
            Spacer()
            if auth.canViewCosts {
                HStack(spacing: 2) {
                    Text("$")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                    TextField("0.00", text: $priceText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.subheadline)
                        .frame(width: 80)
                        .focused($focused)
                        .onChange(of: focused) { _, isFocused in
                            if !isFocused, let newVal = Double(priceText) {
                                var updated = part
                                updated.unitPrice = newVal
                                store.update(updated)
                            }
                        }
                }
            }
        }
        .onAppear { priceText = formatPrice(part.unitPrice) }
        .onChange(of: part.unitPrice) { _, newVal in priceText = formatPrice(newVal) }
        .swipeActions(edge: .trailing) {
            if auth.canViewCosts {
                Button(role: .destructive) {
                    store.delete(part)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    private func formatPrice(_ val: Double) -> String {
        val < 1 ? String(format: "%.3f", val) : String(format: "%.2f", val)
    }
}

struct AddPartSheet: View {
    let section: String
    let fenceType: String
    let store: CustomPartStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var priceText = ""
    @State private var unit = "each"

    let units = ["each", "ft", "roll", "bag", "set", "lb"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Part Details") {
                    TextField("Part Name", text: $name)
                    HStack {
                        Text("Price")
                        Spacer()
                        TextField("0.00", text: $priceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 100)
                    }
                    Picker("Unit", selection: $unit) {
                        ForEach(units, id: \.self) { u in
                            Text(u).tag(u)
                        }
                    }
                }

                Section {
                    HStack {
                        Text("Section")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(section)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Fence Type")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(fenceType == "wood" ? "Wood" : "Chain Link")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Add Part")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add") {
                        let price = Double(priceText) ?? 0
                        let part = CustomPart(
                            name: name.trimmingCharacters(in: .whitespaces),
                            unitPrice: price,
                            unit: unit,
                            section: section,
                            fenceType: fenceType
                        )
                        store.add(part)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    KeyboardDismissIcon()
                }
            }
        }
    }
}

struct SectionHeaderWithAdd: View {
    let title: String
    let section: String
    let fenceType: String
    let store: CustomPartStore
    @State private var showAddSheet = false
    private let auth = AuthManager.shared

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if auth.canUploadPrices {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(.green)
                        .font(.subheadline)
                }
                .sheet(isPresented: $showAddSheet) {
                    AddPartSheet(section: section, fenceType: fenceType, store: store)
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        PriceListView()
    }
}
