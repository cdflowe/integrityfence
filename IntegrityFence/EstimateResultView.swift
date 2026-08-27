import SwiftUI
import UIKit
import PDFKit

struct EstimateResultView: View {
    let initialEstimate: EstimateSummary
    var initialBidCategory: String = ""

    @State private var additionalEstimates: [(estimate: EstimateSummary, category: String)] = []
    @State private var showAddFenceType = false
    @State private var showSaveSheet = false
    @State private var customerName: String
    @State private var customerPhone: String
    @State private var customerAddress: String
    @State private var saved = false
    @State private var saveBidStatus: BidStatus = .working
    @State private var marginPercent: Double
    @State private var marginText: String
    @State private var shareURL: IdentifiableURL?
    @State private var previewURL: IdentifiableURL?
    @State private var showMaterialList = false
    @State private var showSignature = false
    @State private var signatureImage: UIImage?
    @State private var showDiagram = false
    @State private var diagramImage: UIImage?
    @State private var workDescription = ""
    @State private var isGeneratingDesc = false
    @State private var showMaterials = false
    @State private var selectedCustomerID: UUID?
    @State private var customerStore = CustomerStore.shared
    @State private var showCostComparison = false
    @State private var customerTotalText = ""
    @State private var hasCustomTotal = false
    @State private var isUpdatingTotal = false
    @State private var includeDisposal = true

    private var existingBidID: UUID?

    init(estimate: EstimateSummary, bidCategory: String = "") {
        self.initialEstimate = estimate
        self.initialBidCategory = bidCategory
        self.existingBidID = nil
        _customerName = State(initialValue: estimate.customerName)
        _customerPhone = State(initialValue: estimate.customerPhone)
        _customerAddress = State(initialValue: estimate.jobAddress)
        let margin = AppSettings.shared.defaultMarginPercent
        _marginPercent = State(initialValue: margin)
        _marginText = State(initialValue: String(format: "%.0f", margin))
    }

    init(bid: SavedBid) {
        let items = bid.itemsSummary.map { item in
            MaterialLineItem(category: item.category, name: item.name, quantity: item.quantity, unit: item.unit, unitPrice: item.unitPrice)
        }
        var sections: [FenceSection]
        if !bid.savedSections.isEmpty {
            sections = bid.savedSections.map { $0.toFenceSection }
        } else {
            let totalFootage = bid.footage > 0 ? bid.footage : bid.itemsSummary.first(where: { $0.name.lowercased().contains("post") })
                .map { _ in 0.0 } ?? 0
            let parsedHeight = Self.parseHeight(from: bid.fenceDescription)
            var fallback = FenceSection(label: "Section 1", footage: totalFootage > 0 ? totalFootage : Self.parseFootage(from: bid.itemsSummary), hasGate: false, gateType: "Walk")
            fallback.fenceType = bid.fenceDescription
            fallback.heightFeet = parsedHeight
            if fallback.footage > 0 {
                sections = [fallback]
            } else {
                sections = []
            }
        }
        let estimate = EstimateSummary(
            fenceDescription: bid.fenceDescription,
            items: items,
            laborTotal: bid.laborTotal,
            removalFootage: 0,
            customerName: bid.customerName,
            customerPhone: bid.customerPhone,
            jobAddress: bid.customerAddress,
            sections: sections
        )
        self.initialEstimate = estimate
        self.initialBidCategory = bid.category
        self.existingBidID = bid.id
        _customerName = State(initialValue: bid.customerName)
        _customerPhone = State(initialValue: bid.customerPhone)
        _customerAddress = State(initialValue: bid.customerAddress)
        let margin = AppSettings.shared.defaultMarginPercent
        _marginPercent = State(initialValue: margin)
        _marginText = State(initialValue: String(format: "%.0f", margin))
        _saved = State(initialValue: false)
        _saveBidStatus = State(initialValue: bid.status)
        _diagramImage = State(initialValue: bid.diagramImage)
        _customerTotalText = State(initialValue: String(format: "%.2f", bid.grandTotal))
        _hasCustomTotal = State(initialValue: true)
    }

    // MARK: - Combined Estimate (merges all fence types)

    private var allEstimates: [(estimate: EstimateSummary, category: String)] {
        [(initialEstimate, initialBidCategory)] + additionalEstimates
    }

    /// Merged estimate combining all fence types
    private var estimate: EstimateSummary {
        let descriptions = allEstimates.map(\.category).filter { !$0.isEmpty }
        let combinedDesc = descriptions.joined(separator: " + ")

        let allItems = allEstimates.flatMap(\.estimate.items)
        let totalLabor = allEstimates.reduce(0.0) { $0 + $1.estimate.laborTotal }
        let totalRemoval = allEstimates.reduce(0.0) { $0 + $1.estimate.removalFootage }
        let allSections = allEstimates.flatMap(\.estimate.sections)

        return EstimateSummary(
            fenceDescription: combinedDesc.isEmpty ? initialEstimate.fenceDescription : combinedDesc,
            items: allItems,
            laborTotal: totalLabor,
            removalFootage: totalRemoval,
            customerName: customerName,
            customerPhone: customerPhone,
            jobNotes: initialEstimate.jobNotes,
            jobAddress: customerAddress,
            sections: allSections
        )
    }

    private var bidCategory: String {
        allEstimates.map(\.category).filter { !$0.isEmpty }.joined(separator: " + ")
    }

    private var jobSubtotal: Double {
        if includeDisposal {
            return estimate.grandTotal
        }
        return estimate.materialTotal + estimate.laborTotal + estimate.removalTotal
    }

    private var marginAmount: Double {
        (estimate.materialTotal + estimate.laborTotal + estimate.removalTotal) * (marginPercent / 100.0)
    }

    private var customerTotal: Double {
        if hasCustomTotal, let val = Double(customerTotalText), val > 0 {
            return val
        }
        return jobSubtotal + marginAmount
    }

    /// Labor IS profit — profit margin = labor / customerTotal
    private var profitPercent: Double {
        guard customerTotal > 0 else { return 0 }
        return (estimate.laborTotal / customerTotal) * 100.0
    }

    private var comparisonFootage: Double {
        let sectionTotal = estimate.sections.reduce(0.0) { $0 + $1.footage }
        if sectionTotal > 0 { return sectionTotal }
        // Parse from description (e.g. "6' Cedar Privacy — 150 ft")
        if let match = estimate.fenceDescription.range(of: #"(\d+)\s*ft"#, options: .regularExpression),
           let num = Double(estimate.fenceDescription[match].filter(\.isNumber)) {
            return num
        }
        return 100
    }

    private var isBelowBaseMargin: Bool {
        profitPercent < AppSettings.shared.baseProfitMargin
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Image("IntegrityLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 50)
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text("Estimate")
                            .font(.headline)
                            .foregroundStyle(Theme.orange)
                        Text(formattedDate)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !estimate.customerName.isEmpty || !estimate.customerPhone.isEmpty || !estimate.jobAddress.isEmpty {
                Section("Job Info") {
                    if !estimate.customerName.isEmpty {
                        HStack {
                            Text("Customer").font(.subheadline).foregroundStyle(.secondary)
                            Spacer()
                            Text(estimate.customerName).font(.subheadline)
                        }
                    }
                    if !estimate.customerPhone.isEmpty {
                        HStack {
                            Text("Phone").font(.subheadline).foregroundStyle(.secondary)
                            Spacer()
                            Link(estimate.customerPhone, destination: URL(string: "tel:\(estimate.customerPhone.replacingOccurrences(of: "[^0-9+]", with: "", options: .regularExpression))")!)
                                .font(.subheadline)
                        }
                    }
                    if !estimate.jobAddress.isEmpty {
                        Button {
                            openAddressInMaps(estimate.jobAddress)
                        } label: {
                            HStack {
                                Text("Address").font(.subheadline).foregroundStyle(.secondary)
                                Spacer()
                                HStack(spacing: 4) {
                                    Image(systemName: "map.fill")
                                        .font(.caption)
                                    Text(estimate.jobAddress).font(.subheadline)
                                }
                                .foregroundStyle(.blue)
                            }
                        }
                    }
                    if !estimate.jobNotes.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Notes").font(.subheadline).foregroundStyle(.secondary)
                            Text(estimate.jobNotes).font(.caption)
                        }
                    }
                }
            }

            if !estimate.sections.isEmpty {
                Section("Fence Sections") {
                    ForEach(estimate.sections) { section in
                        SectionComparisonRow(section: section)
                    }
                    HStack {
                        Text("Total").font(.subheadline).fontWeight(.semibold)
                        Spacer()
                        Text("\(Int(estimate.sections.reduce(0) { $0 + $1.footage })) ft")
                            .font(.subheadline).fontWeight(.semibold).foregroundStyle(Theme.orange)
                    }
                }
            }

            Section {
                Text(estimate.fenceDescription)
                    .font(.headline)

                if additionalEstimates.count > 0 {
                    ForEach(Array(allEstimates.enumerated()), id: \.offset) { idx, est in
                        HStack(spacing: 8) {
                            Image(systemName: "\(idx + 1).circle.fill")
                                .foregroundStyle(Theme.orange)
                                .font(.caption)
                            Text(est.category)
                                .font(.subheadline)
                            Spacer()
                            Text("$\(est.estimate.grandTotal, specifier: "%.2f")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if idx > 0 {
                                Button {
                                    additionalEstimates.remove(at: idx - 1)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.red)
                                        .font(.caption)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Button {
                    showAddFenceType = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(.green)
                        Text("Add Another Fence Type")
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundStyle(.green)
                    }
                }

                Button {
                    showCostComparison = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chart.bar.fill")
                            .foregroundStyle(.purple)
                        Text("Compare Fence Type Costs")
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundStyle(.purple)
                    }
                }
            }

            Section("Specifications / Work Description") {
                TextField("Describe the work to be performed...", text: $workDescription, axis: .vertical)
                    .lineLimit(4...10)
                    .font(.subheadline)

                Button {
                    generateDescription()
                } label: {
                    HStack {
                        if isGeneratingDesc {
                            ProgressView()
                                .scaleEffect(0.8)
                            Text("Generating...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Image(systemName: "wand.and.stars")
                                .foregroundStyle(Theme.orange)
                            Text("Auto-Generate Description")
                                .font(.caption)
                                .foregroundStyle(Theme.orange)
                        }
                        Spacer()
                    }
                }
                .disabled(isGeneratingDesc)
            }

            Section("Summary") {
                Button {
                    withAnimation { showMaterials.toggle() }
                } label: {
                    HStack {
                        Text("Materials Subtotal")
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("$\(estimate.materialSubtotal, specifier: "%.2f")")
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(showMaterials ? 90 : 0))
                    }
                }
                .buttonStyle(.plain)

                if showMaterials {
                    let grouped = Dictionary(grouping: estimate.items) { $0.category }
                    let categories = grouped.keys.sorted()
                    ForEach(categories, id: \.self) { category in
                        Text(category)
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundStyle(Theme.orange)
                            .listRowSeparator(.hidden, edges: .bottom)
                        ForEach(grouped[category] ?? []) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name)
                                        .font(.caption)
                                    Text("\(formattedQty(item.quantity)) \(item.unit) × $\(item.unitPrice, specifier: item.unitPrice < 1 ? "%.3f" : "%.2f")")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                Spacer()
                                Text("$\(item.extendedPrice, specifier: "%.2f")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                SummaryRow(label: "Sales Tax (\(String(format: "%.2f", AppSettings.shared.taxRate))%)", value: estimate.salesTax)
                SummaryRow(label: "Materials Total", value: estimate.materialTotal, bold: true)

                Divider()

                SummaryRow(label: "Build Labor", value: estimate.laborTotal)

                if estimate.removalFootage > 0 {
                    SummaryRow(label: "Removal (\(Int(estimate.removalFootage)) ft)", value: estimate.removalTotal)
                    SummaryRow(label: "  Crew Payout", value: estimate.removalCrewPay, isDetail: true)
                    SummaryRow(label: "  Company Margin", value: estimate.removalMargin, isDetail: true)
                    if estimate.disposalCost > 0 {
                        HStack {
                            Toggle(isOn: $includeDisposal) {
                                HStack {
                                    Text("Disposal (\(estimate.disposalLoads) load\(estimate.disposalLoads == 1 ? "" : "s"))")
                                        .font(.subheadline)
                                    Spacer()
                                    if includeDisposal {
                                        Text("$\(estimate.disposalCost, specifier: "%.2f")")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .toggleStyle(.switch)
                            .tint(Theme.orange)
                        }
                    }
                }

                Divider()

                SummaryRow(label: "Job Subtotal", value: jobSubtotal, bold: true)
            }

            Section("Company Margin") {
                HStack {
                    Text("Margin Rate")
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
                }

                SummaryRow(label: "Margin (\(Int(marginPercent))%)", value: marginAmount)

                Divider()

                HStack {
                    Text("Customer Total")
                        .font(.title3)
                        .fontWeight(.bold)
                    Spacer()
                    if saveBidStatus == .completed || saveBidStatus == .accepted {
                        Text("$\(customerTotal, specifier: "%.2f")")
                            .font(.title3)
                            .fontWeight(.bold)
                            .foregroundStyle(Theme.orange)
                    } else {
                        HStack(spacing: 2) {
                            Text("$")
                                .font(.title3)
                                .fontWeight(.bold)
                                .foregroundStyle(Theme.orange)
                            TextField("0.00", text: $customerTotalText)
                                .font(.title3)
                                .fontWeight(.bold)
                                .foregroundStyle(Theme.orange)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 120)
                                .onChange(of: customerTotalText) { _, _ in
                                    if !isUpdatingTotal {
                                        hasCustomTotal = true
                                    }
                                }
                        }
                    }
                }
                .padding(.vertical, 4)

                Divider()

                // Profit = Labor
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Profit (Labor)")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text("Base margin: \(Int(AppSettings.shared.baseProfitMargin))%")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("$\(estimate.laborTotal, specifier: "%.2f")")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(isBelowBaseMargin ? .red : .green)
                        Text("\(String(format: "%.1f", profitPercent))%")
                            .font(.caption)
                            .fontWeight(.bold)
                            .foregroundStyle(isBelowBaseMargin ? .red : .green)
                    }
                }

                if isBelowBaseMargin {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.caption)
                        Text("Below base profit margin")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fontWeight(.medium)
                    }
                }
            }

            if existingBidID != nil {
                Section {
                    HStack {
                        Text("Status")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Menu {
                            ForEach(BidStatus.allCases, id: \.self) { status in
                                Button {
                                    saveBidStatus = status
                                    if let bidID = existingBidID {
                                        BidsStore.shared.updateStatus(
                                            BidsStore.shared.bids.first(where: { $0.id == bidID }) ?? SavedBid(estimate: estimate, customerName: "", customerPhone: "", customerAddress: "", category: ""),
                                            to: status
                                        )
                                    }
                                } label: {
                                    Label(status.rawValue, systemImage: status.icon)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: saveBidStatus.icon)
                                    .font(.caption)
                                Text(saveBidStatus.rawValue)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                            }
                            .foregroundStyle(saveBidStatus.color)
                        }
                    }
                } header: {
                    Text("Bid Status")
                }
            }

            if !bidCategory.isEmpty || existingBidID != nil {
                Section {
                    if existingBidID != nil {
                        Button {
                            updateExistingBid()
                        } label: {
                            HStack {
                                Spacer()
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .foregroundStyle(.white)
                                Text(saved ? "Bid Updated" : "Update Bid")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.white)
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.borderless)
                        .listRowBackground(saved ? Color.green : Theme.orange)
                    } else {
                        Button {
                            showSaveSheet = true
                        } label: {
                            HStack {
                                Spacer()
                                if saved {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.white)
                                    Text("Bid Saved")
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
            }

            Section {
                Button {
                    showMaterialList = true
                } label: {
                    HStack {
                        Spacer()
                        Image(systemName: "cart.fill")
                            .foregroundStyle(.white)
                        Text("Material Pickup List")
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Color.teal)

                Button {
                    showDiagram = true
                } label: {
                    HStack {
                        Spacer()
                        Image(systemName: diagramImage != nil ? "checkmark.circle.fill" : "pencil.and.ruler.fill")
                            .foregroundStyle(.white)
                        Text(diagramImage != nil ? "Diagram Drawn" : "Draw Diagram")
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(diagramImage != nil ? Color.green : Color.indigo)

                Button {
                    showSignature = true
                } label: {
                    HStack {
                        Spacer()
                        Image(systemName: signatureImage != nil ? "checkmark.circle.fill" : "signature")
                            .foregroundStyle(.white)
                        Text(signatureImage != nil ? "Rep Signature Captured" : "Sign as Representative")
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(signatureImage != nil ? Color.green : Color.purple)

                Button {
                    if let url = EstimatePDFRenderer.renderToFile(
                        estimate: estimate,
                        customerName: customerName.isEmpty ? nil : customerName,
                        customerTotal: customerTotal,
                        signatureImage: signatureImage,
                        diagramImage: diagramImage,
                        workDescription: workDescription
                    ) {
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
            }
        }
        .navigationTitle("Estimate")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .keyboardDismissButton()
        .onAppear {
            if customerTotalText.isEmpty {
                customerTotalText = String(format: "%.2f", jobSubtotal + marginAmount)
            }
        }
        .onChange(of: marginPercent) { _, _ in
            isUpdatingTotal = true
            customerTotalText = String(format: "%.2f", jobSubtotal + marginAmount)
            hasCustomTotal = false
            isUpdatingTotal = false
        }
        .onChange(of: includeDisposal) { _, _ in
            isUpdatingTotal = true
            customerTotalText = String(format: "%.2f", jobSubtotal + marginAmount)
            hasCustomTotal = false
            isUpdatingTotal = false
        }
        .sheet(isPresented: $showSaveSheet) {
            SaveBidSheet(
                customerName: $customerName,
                customerPhone: $customerPhone,
                customerAddress: $customerAddress,
                bidStatus: $saveBidStatus,
                selectedCustomerID: $selectedCustomerID,
                bidCategory: bidCategory
            ) {
                var bid = SavedBid(estimate: estimate, customerName: customerName, customerPhone: customerPhone, customerAddress: customerAddress, category: bidCategory, diagramImage: diagramImage)
                // Override grandTotal with customerTotal (includes margin)
                bid = SavedBid(
                    id: bid.id, date: bid.date, category: bid.category,
                    fenceDescription: bid.fenceDescription,
                    customerName: bid.customerName,
                    customerPhone: bid.customerPhone,
                    customerAddress: bid.customerAddress,
                    footage: bid.footage,
                    materialTotal: bid.materialTotal,
                    laborTotal: bid.laborTotal,
                    removalTotal: bid.removalTotal,
                    grandTotal: customerTotal,
                    itemsSummary: bid.itemsSummary,
                    status: saveBidStatus,
                    diagramFileName: bid.diagramFileName,
                    savedSections: bid.savedSections
                )
                BidsStore.shared.save(bid)

                // Auto-link bid to customer profile
                if let custID = selectedCustomerID {
                    CustomerStore.shared.linkBid(bid.id, to: custID)
                }

                saved = true
                showSaveSheet = false
            }
            .presentationDetents([.medium, .large])
            .dismissOnTabSwitch()
        }
        .sheet(item: $shareURL) { item in
            ShareSheet(items: [item.url])
                .dismissOnTabSwitch()
        }
        .sheet(isPresented: $showMaterialList) {
            NavigationStack {
                MaterialListView(estimate: estimate)
            }
            .dismissOnTabSwitch()
        }
        .sheet(isPresented: $showCostComparison) {
            NavigationStack {
                FenceCostComparisonView(
                    totalFootage: comparisonFootage,
                    currentDescription: estimate.fenceDescription,
                    currentTotal: estimate.grandTotal
                )
            }
            .dismissOnTabSwitch()
        }
        .fullScreenCover(item: $previewURL) { item in
            PDFPreviewView(url: item.url)
                .dismissOnTabSwitch()
        }
        .fullScreenCover(isPresented: $showDiagram) {
            DiagramDrawingView(sections: estimate.sections, jobAddress: customerAddress) { image in
                diagramImage = image
            }
            .dismissOnTabSwitch()
        }
        .fullScreenCover(isPresented: $showAddFenceType) {
            AddFenceSectionFlow { newEstimate, newCategory in
                additionalEstimates.append((newEstimate, newCategory))
                showAddFenceType = false
            }
            .dismissOnTabSwitch()
        }
        .fullScreenCover(isPresented: $showSignature) {
            SignatureCaptureView(
                customerName: customerName,
                estimateTotal: String(format: "$%.2f", customerTotal)
            ) { image in
                signatureImage = image
            }
            .dismissOnTabSwitch()
        }
    }

    private func generateDescription() {
        isGeneratingDesc = true
        Task {
            let service = LlamaService.shared
            if !service.isLoaded {
                service.loadModel()
            }
            let desc = await service.generateDescription(for: estimate, sections: estimate.sections)
            workDescription = desc
            isGeneratingDesc = false
        }
    }

    private var formattedDate: String {
        let fmt = DateFormatter()
        fmt.dateStyle = .medium
        return fmt.string(from: Date())
    }

    private func formattedQty(_ qty: Double) -> String {
        qty == qty.rounded() ? "\(Int(qty))" : String(format: "%.1f", qty)
    }

    static func parseHeight(from desc: String) -> Int {
        if desc.contains("8'") || desc.contains("8 ft") || desc.lowercased().contains("8 foot") { return 8 }
        if desc.contains("5'") || desc.contains("5 ft") || desc.lowercased().contains("5 foot") { return 5 }
        if desc.contains("4'") || desc.contains("4 ft") || desc.lowercased().contains("4 foot") { return 4 }
        return 6
    }

    static func parseFootage(from items: [SavedLineItem]) -> Double {
        for item in items {
            let name = item.name.lowercased()
            if name.contains("rail") || name.contains("picket") || name.contains("board") || name.contains("mesh") || name.contains("fabric") {
                if item.unit == "ft" || item.unit == "lf" {
                    return item.quantity
                }
            }
        }
        if let postItem = items.first(where: { $0.name.lowercased().contains("line post") || $0.name.lowercased().contains("t-post") }) {
            return max(0, (postItem.quantity - 1) * 8)
        }
        return 0
    }

    private func updateExistingBid() {
        guard let bidID = existingBidID,
              var bid = BidsStore.shared.bids.first(where: { $0.id == bidID }) else { return }
        bid.diagramFileName = diagramImage.flatMap { SavedBid.saveDiagramImage($0) } ?? bid.diagramFileName
        bid.grandTotal = customerTotal
        bid.status = saveBidStatus
        BidsStore.shared.updateBid(bid)
        withAnimation { saved = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation { saved = false }
        }
    }

}

// MARK: - Identifiable URL wrapper

struct IdentifiableURL: Identifiable {
    let id = UUID()
    let url: URL
}

// MARK: - Share Sheet

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - PDF Renderer (customer-facing, single page template)

enum EstimatePDFRenderer {

    static func renderToFile(
        estimate: EstimateSummary,
        customerName: String?,
        customerTotal: Double,
        signatureImage: UIImage? = nil,
        diagramImage: UIImage? = nil,
        workDescription: String = ""
    ) -> URL? {
        let data = render(estimate: estimate, customerName: customerName, customerTotal: customerTotal, signatureImage: signatureImage, diagramImage: diagramImage, workDescription: workDescription)
        let tempDir = FileManager.default.temporaryDirectory
        let fileName = "\(CompanyInfo.name.replacingOccurrences(of: " ", with: "_"))_Estimate.pdf"
        let fileURL = tempDir.appendingPathComponent(fileName)
        do {
            try data.write(to: fileURL)
            return fileURL
        } catch {
            return nil
        }
    }

    /// Generate a blank template PDF and save it to Company Forms
    static func saveTemplateToForms() {
        let blankEstimate = EstimateSummary(
            fenceDescription: "[Fence Description]",
            items: [],
            laborTotal: 0,
            removalFootage: 0,
            customerName: "[Customer Name]",
            jobAddress: "[Job Site Address]"
        )
        let data = render(estimate: blankEstimate, customerName: nil, customerTotal: 0)
        let formsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CompanyForms", isDirectory: true)
        try? FileManager.default.createDirectory(at: formsDir, withIntermediateDirectories: true)
        let dest = formsDir.appendingPathComponent("Estimate_Template.pdf")
        try? data.write(to: dest)
    }

    static func render(
        estimate: EstimateSummary,
        customerName: String?,
        customerTotal: Double,
        signatureImage: UIImage? = nil,
        diagramImage: UIImage? = nil,
        workDescription: String = ""
    ) -> Data {
        let pageWidth: CGFloat = 612
        let pageHeight: CGFloat = 792
        let margin: CGFloat = 40
        let contentWidth = pageWidth - margin * 2
        let orange = UIColor(red: 0.93, green: 0.55, blue: 0.14, alpha: 1.0)

        let format = UIGraphicsPDFRendererFormat()
        let renderer = UIGraphicsPDFRenderer(
            bounds: CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight),
            format: format
        )

        return renderer.pdfData { ctx in
            ctx.beginPage()
            var y: CGFloat = margin

            // ============================================================
            // HEADER: Logo top-left + "Fence Estimate" title top-right
            // ============================================================
            let logoH: CGFloat = 55
            if let logo = UIImage(named: "IntegrityLogo") {
                let logoW = logo.size.width / logo.size.height * logoH
                logo.draw(in: CGRect(x: margin, y: y, width: logoW, height: logoH))
            }

            // Company info below logo
            let companyInfoAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 8),
                .foregroundColor: UIColor.darkGray
            ]
            let companyBoldAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 8),
                .foregroundColor: UIColor.darkGray
            ]
            let infoY = y + logoH + 4
            ("CEO/Founder Mike Spencer" as NSString).draw(at: CGPoint(x: margin, y: infoY), withAttributes: companyBoldAttrs)
            ("(731) 803-2493" as NSString).draw(at: CGPoint(x: margin, y: infoY + 12), withAttributes: companyInfoAttrs)

            // Title block — right side
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 20),
                .foregroundColor: orange
            ]
            let title = "Fence Estimate"
            let titleSize = (title as NSString).size(withAttributes: titleAttrs)
            (title as NSString).draw(
                at: CGPoint(x: margin + contentWidth - titleSize.width, y: y + 8),
                withAttributes: titleAttrs
            )

            // Date — right side below title
            let dateFmt = DateFormatter()
            dateFmt.dateStyle = .long
            let dateStr = dateFmt.string(from: Date())
            let dateAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 10),
                .foregroundColor: UIColor.gray
            ]
            let dateSize = (dateStr as NSString).size(withAttributes: dateAttrs)
            (dateStr as NSString).draw(
                at: CGPoint(x: margin + contentWidth - dateSize.width, y: y + 32),
                withAttributes: dateAttrs
            )

            y += logoH + 30

            // Orange divider
            drawHLine(at: y, x: margin, width: contentWidth, color: orange, thickness: 2)
            y += 10

            // ============================================================
            // CUSTOMER INFO + FENCE DESCRIPTION
            // ============================================================
            let custName = customerName ?? estimate.customerName
            let labelAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 9),
                .foregroundColor: UIColor.gray
            ]
            let custNameAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 12),
                .foregroundColor: UIColor.black
            ]
            let addrAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 10),
                .foregroundColor: UIColor.darkGray
            ]

            // Left column: customer info
            if !custName.isEmpty {
                ("Prepared for:" as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: labelAttrs)
                y += 13
                (custName as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: custNameAttrs)
                y += 16
            }
            if !estimate.customerPhone.isEmpty {
                (estimate.customerPhone as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: addrAttrs)
                y += 14
            }
            if !estimate.jobAddress.isEmpty {
                (estimate.jobAddress as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: addrAttrs)
                y += 14
            }
            if !estimate.jobNotes.isEmpty {
                let notesAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.italicSystemFont(ofSize: 9),
                    .foregroundColor: UIColor.gray
                ]
                let notesRect = CGRect(x: margin, y: y, width: contentWidth, height: 30)
                (estimate.jobNotes as NSString).draw(
                    with: notesRect, options: .usesLineFragmentOrigin,
                    attributes: notesAttrs, context: nil
                )
                y += 14
            }
            y += 4

            // Fence description
            let descAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 11),
                .foregroundColor: orange
            ]
            (estimate.fenceDescription as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: descAttrs)
            y += 18

            // ============================================================
            // SPECIFICATIONS / WORK DESCRIPTION
            // ============================================================
            if !workDescription.isEmpty {
                let specHeaderAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: 11),
                    .foregroundColor: orange
                ]
                ("SPECIFICATIONS" as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: specHeaderAttrs)
                y += 16

                drawHLine(at: y, x: margin, width: contentWidth, color: UIColor.lightGray, thickness: 0.5)
                y += 6

                let specAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 10),
                    .foregroundColor: UIColor.black
                ]
                let specRect = CGRect(x: margin, y: y, width: contentWidth, height: 300)
                (workDescription as NSString).draw(
                    with: specRect, options: .usesLineFragmentOrigin,
                    attributes: specAttrs, context: nil
                )
                let specSize = (workDescription as NSString).boundingRect(
                    with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
                    options: .usesLineFragmentOrigin, attributes: specAttrs, context: nil
                )
                y += specSize.height + 10
            }

            // ============================================================
            // DIAGRAM (if drawn) — before total
            // ============================================================
            if let diagram = diagramImage {
                y += 6
                let remainingSpace = pageHeight - y - 120 // need room for total below
                let diagramMaxH: CGFloat = min(remainingSpace, 200)
                if diagramMaxH < 100 {
                    ctx.beginPage()
                    y = margin
                }
                ("Diagram" as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 11),
                    .foregroundColor: orange
                ])
                y += 16
                let aspect = diagram.size.width / diagram.size.height
                let dW = min(contentWidth, 300 * aspect)
                let dH = dW / aspect
                let dX = margin + (contentWidth - dW) / 2
                diagram.draw(in: CGRect(x: dX, y: y, width: dW, height: min(dH, 200)))
                y += min(dH, 200) + 10
            }

            // ============================================================
            // ESTIMATE TOTAL — below diagram
            // ============================================================
            y += 4
            drawHLine(at: y, x: margin, width: contentWidth, color: orange, thickness: 2)
            y += 10

            let totalLabelAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 16),
                .foregroundColor: UIColor.black
            ]
            let totalValueAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 16),
                .foregroundColor: orange
            ]
            let estLabel = "Estimate Total"
            (estLabel as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: totalLabelAttrs)
            let totalStr = String(format: "$%.2f", customerTotal)
            let totalW = (totalStr as NSString).size(withAttributes: totalValueAttrs).width
            (totalStr as NSString).draw(
                at: CGPoint(x: margin + contentWidth - totalW, y: y),
                withAttributes: totalValueAttrs
            )
            y += 22

            if estimate.removalFootage > 0 {
                let removalNote = "Includes removal of \(Int(estimate.removalFootage)) ft of existing fence"
                let noteAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.italicSystemFont(ofSize: 8),
                    .foregroundColor: UIColor.gray
                ]
                (removalNote as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: noteAttrs)
                y += 14
            }

            // ============================================================
            // PAGE 2: TERMS & CONDITIONS + SIGNATURES
            // ============================================================
            ctx.beginPage()
            y = margin

            // Logo top-left again on page 2
            if let logo = UIImage(named: "IntegrityLogo") {
                let logoH2: CGFloat = 40
                let logoW2 = logo.size.width / logo.size.height * logoH2
                logo.draw(in: CGRect(x: margin, y: y, width: logoW2, height: logoH2))
                y += logoH2 + 10
            }

            drawHLine(at: y, x: margin, width: contentWidth, color: orange, thickness: 2)
            y += 14

            // --- Terms & Conditions ---
            let tcTitleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 12),
                .foregroundColor: UIColor.black
            ]
            ("TERMS & CONDITIONS" as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: tcTitleAttrs)
            y += 18

            let tcAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 8.5),
                .foregroundColor: UIColor.darkGray
            ]
            let termsText = """
            \(CompanyInfo.name) is not a surveyor and takes no responsibility for locating property lines. \
            \(CompanyInfo.name) will call 811 to have utilities marked. Homeowner must ensure fence is installed \
            within property lines. We are not responsible for damages if utilities are not located or not \
            marked correctly. All invoices must be paid in full upon completion of work. Cash, check, or \
            card accepted. Late or delinquent accounts may incur additional fees. Customer is responsible \
            for showing location of any private lines not marked by utility companies.
            """
            let tcRect = CGRect(x: margin, y: y, width: contentWidth, height: 120)
            (termsText as NSString).draw(with: tcRect, options: .usesLineFragmentOrigin, attributes: tcAttrs, context: nil)
            let tcSize = (termsText as NSString).boundingRect(
                with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
                options: .usesLineFragmentOrigin, attributes: tcAttrs, context: nil
            )
            y += tcSize.height + 20

            let validNote = "This estimate is valid for 30 days from the date above."
            let validAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.italicSystemFont(ofSize: 9),
                .foregroundColor: UIColor.gray
            ]
            (validNote as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: validAttrs)
            y += 30

            // ============================================================
            // SIGNATURE SECTION
            // Rep on LEFT, Customer on RIGHT — single set
            // ============================================================
            drawHLine(at: y, x: margin, width: contentWidth, color: UIColor.lightGray, thickness: 0.5)
            y += 12

            let sigLabelAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 9),
                .foregroundColor: UIColor.gray
            ]
            let sigTextAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 7),
                .foregroundColor: UIColor.gray
            ]
            let sigNameAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 9),
                .foregroundColor: UIColor.black
            ]
            let sigBlockWidth: CGFloat = (contentWidth - 40) / 2
            let sigLineW: CGFloat = sigBlockWidth - 90
            let sigDateW: CGFloat = 80
            let sigTopY = y

            // === LEFT: Integrity Representative ===
            let repX = margin
            ("\(CompanyInfo.name) Representative:" as NSString).draw(at: CGPoint(x: repX, y: y), withAttributes: sigLabelAttrs)

            var repSigLineY = y + 14
            if let sig = signatureImage {
                let sigImgH: CGFloat = 35
                let sigImgW: CGFloat = sigImgH * 3
                sig.draw(in: CGRect(x: repX, y: repSigLineY, width: sigImgW, height: sigImgH))
                repSigLineY += sigImgH + 2
            } else {
                repSigLineY += 30
            }

            drawHLine(at: repSigLineY, x: repX, width: sigLineW, color: UIColor.darkGray, thickness: 0.5)
            ("Mike Spencer" as NSString).draw(at: CGPoint(x: repX, y: repSigLineY + 2), withAttributes: sigNameAttrs)

            let repDateX = repX + sigLineW + 10
            drawHLine(at: repSigLineY, x: repDateX, width: sigDateW, color: UIColor.darkGray, thickness: 0.5)
            if signatureImage != nil {
                let sigDateFmt = DateFormatter()
                sigDateFmt.dateStyle = .short
                let sigDateStr = sigDateFmt.string(from: Date())
                let sigDateFillAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 9),
                    .foregroundColor: UIColor.black
                ]
                (sigDateStr as NSString).draw(at: CGPoint(x: repDateX + 2, y: repSigLineY - 12), withAttributes: sigDateFillAttrs)
            }
            ("Date" as NSString).draw(at: CGPoint(x: repDateX, y: repSigLineY + 2), withAttributes: sigTextAttrs)

            // === RIGHT: Customer ===
            let custX = margin + contentWidth - sigBlockWidth
            ("Customer:" as NSString).draw(at: CGPoint(x: custX, y: sigTopY), withAttributes: sigLabelAttrs)

            let custSigLineY = repSigLineY
            drawHLine(at: custSigLineY, x: custX, width: sigLineW, color: UIColor.darkGray, thickness: 0.5)
            ("Signature" as NSString).draw(at: CGPoint(x: custX, y: custSigLineY + 2), withAttributes: sigTextAttrs)

            let custDateX = custX + sigLineW + 10
            drawHLine(at: custSigLineY, x: custDateX, width: sigDateW, color: UIColor.darkGray, thickness: 0.5)
            ("Date" as NSString).draw(at: CGPoint(x: custDateX, y: custSigLineY + 2), withAttributes: sigTextAttrs)

            // ============================================================
            // FOOTER — page 2
            // ============================================================
            let footerY = pageHeight - 40
            let footerAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.italicSystemFont(ofSize: 8),
                .foregroundColor: UIColor.gray
            ]
            let footer = CompanyInfo.tagline.isEmpty ? CompanyInfo.fullName : "\(CompanyInfo.fullName) — \(CompanyInfo.tagline)"
            let footerSize = (footer as NSString).size(withAttributes: footerAttrs)
            (footer as NSString).draw(
                at: CGPoint(x: (pageWidth - footerSize.width) / 2, y: footerY),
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

// MARK: - PDF Preview

struct PDFPreviewView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var shareItem: IdentifiableURL?

    var body: some View {
        NavigationStack {
            PDFKitView(url: url)
                .navigationTitle("Estimate Preview")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Close") { dismiss() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            shareItem = IdentifiableURL(url: url)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .fontWeight(.semibold)
                        }
                    }
                }
                .sheet(item: $shareItem) { item in
                    ShareSheet(items: [item.url])
                }
        }
    }
}

struct PDFKitView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.document = PDFDocument(url: url)
        return pdfView
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        uiView.document = PDFDocument(url: url)
    }
}

struct SummaryRow: View {
    let label: String
    let value: Double
    var bold: Bool = false
    var isDetail: Bool = false

    var body: some View {
        HStack {
            Text(label)
                .font(isDetail ? .caption : .subheadline)
                .fontWeight(bold ? .semibold : .regular)
                .foregroundStyle(isDetail ? .secondary : .primary)
            Spacer()
            Text("$\(value, specifier: "%.2f")")
                .font(isDetail ? .caption : .subheadline)
                .fontWeight(bold ? .semibold : .regular)
                .foregroundStyle(isDetail ? .secondary : .primary)
        }
    }
}

// MARK: - Save Bid Sheet

struct SaveBidSheet: View {
    @Binding var customerName: String
    @Binding var customerPhone: String
    @Binding var customerAddress: String
    @Binding var bidStatus: BidStatus
    @Binding var selectedCustomerID: UUID?
    let bidCategory: String
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var customerStore = CustomerStore.shared

    var body: some View {
        NavigationStack {
            List {
                Section("Customer") {
                    if !customerStore.customers.isEmpty {
                        Picker("From Profile", selection: $selectedCustomerID) {
                            Text("Manual Entry").tag(UUID?.none)
                            ForEach(customerStore.customers) { c in
                                Text(c.name).tag(UUID?.some(c.id))
                            }
                        }
                        .tint(Theme.orange)
                        .onChange(of: selectedCustomerID) { _, newID in
                            if let id = newID, let c = customerStore.customer(for: id) {
                                customerName = c.name
                                customerPhone = c.phone
                                customerAddress = c.address
                            }
                        }
                    }
                    TextField("Customer Name (optional)", text: $customerName)
                    TextField("Phone Number", text: $customerPhone)
                        .keyboardType(.phonePad)
                    TextField("Address", text: $customerAddress)

                    if let id = selectedCustomerID, let c = customerStore.customer(for: id) {
                        HStack(spacing: 8) {
                            Image(systemName: "person.crop.circle.badge.checkmark")
                                .foregroundStyle(.green)
                            Text("Bid will be linked to \(c.name)'s profile")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Bid Status") {
                    ForEach(BidStatus.allCases, id: \.self) { status in
                        Button {
                            bidStatus = status
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: status.icon)
                                    .foregroundStyle(status.color)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(status.rawValue)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                        .foregroundStyle(.primary)
                                    Text(statusDescription(status))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if bidStatus == status {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(status.color)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                Section {
                    Text("Saving to **\(bidCategory)**")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Save Bid")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func statusDescription(_ status: BidStatus) -> String {
        switch status {
        case .working: return "Still preparing this estimate"
        case .out: return "Sent to the customer"
        case .accepted: return "Customer accepted the bid"
        case .completed: return "Job is finished"
        case .lost: return "Customer didn't go with this bid"
        }
    }
}

// MARK: - Section Comparison Row

struct SectionComparisonRow: View {
    let section: FenceSection
    var onSelectFenceType: ((String, EstimateSummary) -> Void)?
    @State private var expanded = false
    @State private var showConfirm = false
    @State private var pendingSelection: (name: String, estimate: EstimateSummary)?

    struct ComparisonResult {
        let name: String
        let total: Double
        let estimate: EstimateSummary
    }

    private var comparisons: [ComparisonResult] {
        let footage = section.footage
        guard footage > 0 else { return [] }
        let height = section.heightFeet
        var results: [ComparisonResult] = []

        for style in WoodFenceStyle.allCases {
            let styleHeight = style.is8Foot ? 8 : 6
            guard styleHeight == height else { continue }
            guard style.rawValue != section.fenceType else { continue }
            let input = WoodFenceCalculator.Inputs(totalFootage: footage, style: style)
            let est = WoodFenceCalculator.calculate(input)
            results.append(ComparisonResult(name: style.rawValue, total: est.grandTotal, estimate: est))
        }

        if let fenceHeight = FenceHeight(rawValue: height) {
            for color in ChainLinkColor.allCases {
                let name = "\(fenceHeight.label) \(color.rawValue) Chain Link"
                guard name != section.fenceType else { continue }
                let input = ChainLinkCalculator.Inputs(totalFootage: footage, height: fenceHeight, color: color, endPosts: 2)
                let est = ChainLinkCalculator.calculate(input)
                results.append(ComparisonResult(name: name, total: est.grandTotal, estimate: est))
            }
        }

        for ft in CustomFenceTypeStore.shared.types where ft.heightFeet == height {
            guard ft.displayName != section.fenceType else { continue }
            let input = CustomFenceCalculator.Inputs(totalFootage: footage, fenceType: ft)
            let est = CustomFenceCalculator.calculate(input)
            results.append(ComparisonResult(name: ft.displayName, total: est.grandTotal, estimate: est))
        }

        return results.sorted { $0.total < $1.total }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(section.label)
                    .font(.subheadline)
                    .fontWeight(.medium)
                Spacer()
                HStack(spacing: 2) {
                    Text("\(Int(section.footage))")
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Text("ft")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 6) {
                Text(section.fenceType.isEmpty ? "Unknown" : section.fenceType)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\u{2022}")
                    .font(.caption2)
                    .foregroundStyle(.quaternary)
                Text("\(section.heightFeet)' height")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                withAnimation { expanded.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chart.bar.fill")
                        .font(.caption2)
                        .foregroundStyle(.purple)
                    Text("Compare Costs")
                        .font(.caption)
                        .foregroundStyle(.purple)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
            }
            .buttonStyle(.plain)

            if expanded {
                let items = comparisons
                if items.isEmpty {
                    Text("No other \(section.heightFeet)' fence types available to compare")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 8)
                } else {
                    VStack(spacing: 6) {
                        ForEach(items, id: \.name) { item in
                            HStack {
                                Text(item.name)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("$\(item.total, specifier: "%.0f")")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                if onSelectFenceType != nil {
                                    Button {
                                        pendingSelection = (item.name, item.estimate)
                                        showConfirm = true
                                    } label: {
                                        Text("Select")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Theme.orange)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.leading, 8)
                    .padding(.top, 2)
                }
            }
        }
        .padding(.vertical, 2)
        .alert("Switch Fence Type?", isPresented: $showConfirm) {
            Button("Switch", role: .destructive) {
                if let sel = pendingSelection {
                    onSelectFenceType?(sel.name, sel.estimate)
                    withAnimation { expanded = false }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let sel = pendingSelection {
                Text("This will change the bid to \(sel.name) and update all materials, labor, and totals.")
            }
        }
    }
}

// MARK: - Fence Cost Comparison View

struct FenceCostComparisonView: View {
    let totalFootage: Double
    let currentDescription: String
    let currentTotal: Double
    @Environment(\.dismiss) private var dismiss

    struct ComparisonItem: Identifiable {
        let id = UUID()
        let name: String
        let category: String
        let materialTotal: Double
        let laborTotal: Double
        let grandTotal: Double
        let isCurrent: Bool
    }

    private var comparisons: [ComparisonItem] {
        var results: [ComparisonItem] = []
        let footage = totalFootage

        // Wood styles
        for style in WoodFenceStyle.allCases {
            let input = WoodFenceCalculator.Inputs(totalFootage: footage, style: style)
            let est = WoodFenceCalculator.calculate(input)
            results.append(ComparisonItem(
                name: style.rawValue, category: "Wood",
                materialTotal: est.materialTotal, laborTotal: est.laborTotal,
                grandTotal: est.grandTotal,
                isCurrent: currentDescription.contains(style.rawValue)
            ))
        }

        // Chain Link combos
        for height in FenceHeight.allCases {
            for color in ChainLinkColor.allCases {
                let input = ChainLinkCalculator.Inputs(
                    totalFootage: footage, height: height, color: color, endPosts: 2
                )
                let est = ChainLinkCalculator.calculate(input)
                let name = "\(height.label) \(color.rawValue) Chain Link"
                results.append(ComparisonItem(
                    name: name, category: "Chain Link",
                    materialTotal: est.materialTotal, laborTotal: est.laborTotal,
                    grandTotal: est.grandTotal,
                    isCurrent: currentDescription.contains(color.rawValue) && currentDescription.contains("Chain")
                ))
            }
        }

        // Custom fence types
        let customTypes = CustomFenceTypeStore.shared.types
        for fenceType in customTypes {
            let input = CustomFenceCalculator.Inputs(totalFootage: footage, fenceType: fenceType)
            let est = CustomFenceCalculator.calculate(input)
            results.append(ComparisonItem(
                name: fenceType.displayName, category: fenceType.category,
                materialTotal: est.materialTotal, laborTotal: est.laborTotal,
                grandTotal: est.grandTotal,
                isCurrent: currentDescription.contains(fenceType.name)
            ))
        }

        return results.sorted { $0.grandTotal < $1.grandTotal }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Comparing costs for")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(Int(totalFootage)) linear feet")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundStyle(Theme.orange)
                    }
                    Spacer()
                    Image(systemName: "ruler.fill")
                        .font(.title)
                        .foregroundStyle(.secondary)
                }
            }

            let grouped = Dictionary(grouping: comparisons) { $0.category }
            let categories = grouped.keys.sorted()

            ForEach(categories, id: \.self) { category in
                Section {
                    ForEach(grouped[category] ?? []) { item in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(item.name)
                                        .font(.subheadline)
                                        .fontWeight(item.isCurrent ? .bold : .regular)
                                    if item.isCurrent {
                                        Text("CURRENT")
                                            .font(.system(size: 8, weight: .heavy))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Theme.orange)
                                            .clipShape(Capsule())
                                    }
                                }
                                HStack(spacing: 12) {
                                    Text("Material: $\(item.materialTotal, specifier: "%.0f")")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text("Labor: $\(item.laborTotal, specifier: "%.0f")")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text("$\(item.grandTotal, specifier: "%.0f")")
                                .font(.headline)
                                .fontWeight(.bold)
                                .foregroundStyle(item.isCurrent ? Theme.orange : .primary)
                        }
                        .padding(.vertical, 2)
                        .listRowBackground(item.isCurrent ? Theme.orange.opacity(0.08) : nil)
                    }
                } header: {
                    HStack(spacing: 6) {
                        Image(systemName: categoryIcon(category))
                            .foregroundStyle(categoryColor(category))
                        Text(category)
                    }
                }
            }

            Section {
                Text("Estimates are base material + labor costs for \(Int(totalFootage)) ft with no gates, corners, or removal. Actual costs will vary based on job specifics.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .navigationTitle("Cost Comparison")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { dismiss() }
            }
        }
    }

    private func categoryIcon(_ category: String) -> String {
        switch category.lowercased() {
        case "wood": return "tree.fill"
        case "chain link": return "circle.grid.cross.fill"
        case "vinyl": return "square.grid.3x3.fill"
        case "composite": return "square.stack.3d.up.fill"
        case "aluminum": return "line.3.horizontal"
        default: return "square.dashed"
        }
    }

    private func categoryColor(_ category: String) -> Color {
        switch category.lowercased() {
        case "wood": return .orange
        case "chain link": return .green
        case "vinyl": return .blue
        case "composite": return .brown
        case "aluminum": return .gray
        default: return .purple
        }
    }
}

#Preview {
    let sample = EstimateSummary(
        fenceDescription: "6' Cedar Privacy — 150 ft",
        items: [
            MaterialLineItem(category: "Posts", name: "4x4x8 Post", quantity: 20, unit: "ea", unitPrice: 8.88),
            MaterialLineItem(category: "Pickets", name: "6' Cedar Picket", quantity: 350, unit: "ea", unitPrice: 3.40),
        ],
        laborTotal: 675,
        removalFootage: 100
    )
    NavigationStack {
        EstimateResultView(estimate: sample, bidCategory: "6' Cedar Privacy")
    }
}
