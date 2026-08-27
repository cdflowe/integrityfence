import SwiftUI

struct WoodFenceEstimatorView: View {
    let style: WoodFenceStyle
    /// When set, operates in "add-on" mode — calls back instead of navigating to result
    var onAddEstimate: ((EstimateSummary) -> Void)?

    @State private var input: WoodFenceCalculator.Inputs
    @State private var laborRateText: String
    @State private var removalText = ""
    @State private var result: EstimateSummary?
    @State private var navigateToResult = false
    @State private var customerName = ""
    @State private var customerPhone = ""
    @State private var jobAddress = ""
    @State private var jobNotes = ""
    @State private var selectedCustomerID: UUID?
    @State private var customerStore = CustomerStore.shared
    @State private var sections: [FenceSection] = [FenceSection(label: "Section 1", footage: 0, hasGate: false, gateType: "Walk")]
    @State private var removalType = "Wood"
    @State private var includeDisposal = true
    @State private var customItems: [CustomLineItem] = []
    @State private var showResetAlert = false

    private var draftKey: String { "wood_\(style.rawValue)" }

    init(style: WoodFenceStyle, customerName: String = "", customerPhone: String = "", jobAddress: String = "", onAddEstimate: ((EstimateSummary) -> Void)? = nil) {
        self.style = style
        self.onAddEstimate = onAddEstimate

        // Restore from draft if available (only for standalone, not add-on mode)
        if onAddEstimate == nil,
           let draft = EstimateDraftStore.shared.load(forKey: "wood_\(style.rawValue)") {
            _input = State(initialValue: WoodFenceCalculator.Inputs(
                style: style,
                corners: draft.corners,
                singleGates: draft.singleGates,
                doubleGates: draft.doubleGates,
                singleGateSwing: GateSwing(rawValue: draft.singleGateSwing) ?? .swingIn,
                doubleGateSwing: GateSwing(rawValue: draft.doubleGateSwing) ?? .swingIn
            ))
            _laborRateText = State(initialValue: draft.laborRateText.isEmpty ? String(format: "%.2f", style.laborRatePerFoot) : draft.laborRateText)
            _customerName = State(initialValue: draft.customerName)
            _customerPhone = State(initialValue: draft.customerPhone)
            _jobAddress = State(initialValue: draft.jobAddress)
            _jobNotes = State(initialValue: draft.jobNotes)
            _removalText = State(initialValue: draft.removalText)
            _removalType = State(initialValue: draft.removalType)
            _includeDisposal = State(initialValue: draft.includeDisposal)
            _sections = State(initialValue: EstimateDraftStore.toFenceSections(draft.sections))
            _customItems = State(initialValue: EstimateDraftStore.toCustomLineItems(draft.customItems))
        } else {
            _input = State(initialValue: WoodFenceCalculator.Inputs(style: style))
            _laborRateText = State(initialValue: String(format: "%.2f", style.laborRatePerFoot))
            _customerName = State(initialValue: customerName)
            _customerPhone = State(initialValue: customerPhone)
            _jobAddress = State(initialValue: jobAddress)
        }
    }

    private var totalFootage: Double {
        sections.reduce(0) { $0 + $1.footage }
    }

    var body: some View {
        Form {
            if onAddEstimate == nil {
                Section("Customer Info") {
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
                                jobAddress = c.address
                            }
                        }
                    }
                    TextField("Customer Name", text: $customerName)
                    TextField("Phone Number", text: $customerPhone)
                        .keyboardType(.phonePad)
                    TextField("Job Site Address", text: $jobAddress)
                    TextField("Notes", text: $jobNotes, axis: .vertical)
                        .lineLimit(3...6)

                    if !customerName.trimmingCharacters(in: .whitespaces).isEmpty && selectedCustomerID == nil {
                        Button {
                            let profile = CustomerProfile(
                                name: customerName.trimmingCharacters(in: .whitespaces),
                                phone: customerPhone,
                                address: jobAddress
                            )
                            customerStore.add(profile)
                            selectedCustomerID = profile.id
                        } label: {
                            HStack {
                                Image(systemName: "person.crop.circle.badge.plus")
                                    .foregroundStyle(Theme.orange)
                                Text("Add to Customer Profiles")
                                    .foregroundStyle(Theme.orange)
                                    .fontWeight(.medium)
                            }
                            .font(.subheadline)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }

            Section("Fence Details") {
                HStack {
                    Text("Style")
                    Spacer()
                    Text(style.rawValue).foregroundStyle(.secondary)
                }
            }

            Section {
                ForEach($sections) { $section in
                    MeasurementSectionRow(section: $section)
                }
                .onDelete { indices in sections.remove(atOffsets: indices) }

                Button {
                    sections.append(FenceSection(label: "Section \(sections.count + 1)", footage: 0, hasGate: false, gateType: "Walk"))
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Theme.orange)
                        Text("Add Section")
                            .foregroundStyle(Theme.orange)
                    }
                }

                HStack {
                    Text("Total Footage")
                        .fontWeight(.semibold)
                    Spacer()
                    Text("\(Int(totalFootage)) ft")
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.orange)
                }
            } header: {
                Text("Measurements")
            } footer: {
                Text("Add each fence run as a section. Total footage calculates automatically.")
            }

            InlineFenceCostComparison(
                footage: totalFootage,
                currentType: style.rawValue,
                heightFeet: style.is8Foot ? 8 : 6
            )

            Section("Layout") {
                Stepper("Corners: \(input.corners)", value: $input.corners, in: 0...20)
                Stepper("Single Gates: \(input.singleGates)", value: $input.singleGates, in: 0...10)
                if input.singleGates > 0 {
                    Picker("Single Gate Swing", selection: $input.singleGateSwing) {
                        ForEach(GateSwing.allCases) { swing in
                            Text(swing.label).tag(swing)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Stepper("Double Gates: \(input.doubleGates)", value: $input.doubleGates, in: 0...10)
                if input.doubleGates > 0 {
                    Picker("Double Gate Swing", selection: $input.doubleGateSwing) {
                        ForEach(GateSwing.allCases) { swing in
                            Text(swing.label).tag(swing)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }

            Section("Labor") {
                HStack {
                    Text("Labor Rate ($/ft)")
                    Spacer()
                    TextField("0.00", text: $laborRateText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 100)
                }
                HStack {
                    Text("Estimated Labor")
                    Spacer()
                    Text("$\(totalFootage * (Double(laborRateText) ?? style.laborRatePerFoot), specifier: "%.2f")")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Old Fence Removal") {
                HStack {
                    Text("Removal (ft)")
                    Spacer()
                    TextField("0", text: $removalText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 100)
                }
                if let feet = Double(removalText), feet > 0 {
                    Picker("Fence Type", selection: $removalType) {
                        Text("Chain Link").tag("Chain Link")
                        Text("Wood").tag("Wood")
                        Text("Other").tag("Other")
                    }
                    Toggle("Include Disposal", isOn: $includeDisposal)
                    HStack {
                        Text("Removal charge")
                        Spacer()
                        Text("$\(feet * AppSettings.shared.removalRatePerFoot, specifier: "%.2f")")
                            .foregroundStyle(.secondary)
                    }
                    if includeDisposal {
                        let loads = max(1, Int(ceil(feet / AppSettings.shared.feetPerDisposalLoad)))
                        HStack {
                            Text("Disposal (\(loads) load\(loads == 1 ? "" : "s"))")
                            Spacer()
                            Text("$\(Double(loads) * AppSettings.shared.disposalCostPerLoad, specifier: "%.2f")")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Other Items") {
                ForEach($customItems) { $item in
                    VStack(spacing: 8) {
                        TextField("Item name", text: $item.name)
                            .font(.subheadline)
                        HStack {
                            HStack(spacing: 2) {
                                Text("Qty:")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField("1", value: $item.quantity, format: .number)
                                    .keyboardType(.decimalPad)
                                    .frame(width: 50)
                                    .font(.subheadline)
                                    .multilineTextAlignment(.trailing)
                            }
                            Spacer()
                            HStack(spacing: 2) {
                                Text("$")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField("0.00", value: $item.unitPrice, format: .number)
                                    .keyboardType(.decimalPad)
                                    .frame(width: 70)
                                    .font(.subheadline)
                                    .multilineTextAlignment(.trailing)
                            }
                            Spacer()
                            Text("= $\(item.quantity * item.unitPrice, specifier: "%.2f")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { indices in customItems.remove(atOffsets: indices) }

                Button {
                    customItems.append(CustomLineItem())
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Theme.orange)
                        Text("Add Custom Item")
                            .foregroundStyle(Theme.orange)
                    }
                }
            }

            Section {
                Button {
                    buildResult()
                    if let onAddEstimate, let result {
                        onAddEstimate(result)
                    } else {
                        clearDraft()
                        navigateToResult = true
                    }
                } label: {
                    HStack {
                        Spacer()
                        Text(onAddEstimate != nil ? "Save Section" : "Calculate Estimate")
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(totalFootage > 0 ? Theme.orange : Color.gray)
                .disabled(totalFootage == 0)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .keyboardDismissButton()
        .navigationTitle(style.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $navigateToResult) {
            if let result {
                EstimateResultView(estimate: result, bidCategory: style.rawValue)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .popToRoot)) { _ in
            navigateToResult = false
        }
        .onDisappear {
            if onAddEstimate == nil { saveDraft() }
        }
        .onChange(of: customerName) { _, _ in debounceSave() }
        .onChange(of: sections.count) { _, _ in debounceSave() }
        .toolbar {
            if onAddEstimate == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showResetAlert = true
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .foregroundStyle(.red)
                    }
                }
            }
        }
        .alert("Reset Estimate?", isPresented: $showResetAlert) {
            Button("Reset", role: .destructive) {
                customerName = ""
                customerPhone = ""
                jobAddress = ""
                jobNotes = ""
                sections = [FenceSection(label: "Section 1", footage: 0, hasGate: false, gateType: "Walk")]
                laborRateText = String(format: "%.2f", style.laborRatePerFoot)
                removalText = ""
                removalType = "Wood"
                includeDisposal = true
                customItems.removeAll()
                input = WoodFenceCalculator.Inputs(style: style)
                selectedCustomerID = nil
                clearDraft()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will clear all fields and reset the estimate. This cannot be undone.")
        }
    }

    private func debounceSave() {
        guard onAddEstimate == nil else { return }
        saveDraft()
    }

    private func saveDraft() {
        var draft = EstimateDraftStore.DraftData()
        draft.customerName = customerName
        draft.customerPhone = customerPhone
        draft.jobAddress = jobAddress
        draft.jobNotes = jobNotes
        draft.sections = EstimateDraftStore.toDraftSections(sections)
        draft.laborRateText = laborRateText
        draft.removalText = removalText
        draft.removalType = removalType
        draft.includeDisposal = includeDisposal
        draft.corners = input.corners
        draft.singleGates = input.singleGates
        draft.doubleGates = input.doubleGates
        draft.singleGateSwing = input.singleGateSwing.rawValue
        draft.doubleGateSwing = input.doubleGateSwing.rawValue
        draft.customItems = EstimateDraftStore.toDraftCustomItems(customItems)
        EstimateDraftStore.shared.save(draft, forKey: draftKey)
    }

    private func clearDraft() {
        EstimateDraftStore.shared.clear(forKey: draftKey)
    }

    private func buildResult() {
        input.totalFootage = totalFootage
        input.numberOfRuns = sections.count
        input.laborRateOverride = Double(laborRateText)
        input.removalFootage = Double(removalText) ?? 0
        var summary = WoodFenceCalculator.calculate(input)

        // Add custom line items
        let customMaterialItems = customItems
            .filter { !$0.name.isEmpty && $0.unitPrice > 0 }
            .map { item in
                MaterialLineItem(category: "Other", name: item.name, quantity: item.quantity, unit: "ea", unitPrice: item.unitPrice)
            }

        let taggedSections = sections.map { s in
            var tagged = s
            tagged.fenceType = style.rawValue
            tagged.heightFeet = style.is8Foot ? 8 : 6
            return tagged
        }
        summary = EstimateSummary(
            fenceDescription: summary.fenceDescription,
            items: summary.items + customMaterialItems,
            laborTotal: summary.laborTotal,
            removalFootage: summary.removalFootage,
            customerName: customerName,
            customerPhone: customerPhone,
            jobNotes: jobNotes,
            jobAddress: jobAddress,
            sections: taggedSections
        )
        result = summary
    }
}

#Preview {
    NavigationStack {
        WoodFenceEstimatorView(style: .cedarPrivacy6)
    }
}
