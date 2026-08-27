import SwiftUI

// MARK: - Custom Fence Estimator View

struct CustomFenceEstimatorView: View {
    let fenceType: CustomFenceType
    var onAddEstimate: ((EstimateSummary) -> Void)?

    @State private var sections: [FenceSection] = [FenceSection(label: "Section 1", footage: 0, hasGate: false, gateType: "Walk")]
    @State private var corners: Int = 0
    @State private var walkGates: Int = 0
    @State private var doubleGates: Int = 0
    @State private var removalText = ""
    @State private var laborRateText: String
    @State private var customerName = ""
    @State private var customerPhone = ""
    @State private var jobAddress = ""
    @State private var jobNotes = ""
    @State private var result: EstimateSummary?
    @State private var navigateToResult = false
    @State private var selectedCustomerID: UUID?
    @State private var customerStore = CustomerStore.shared
    @State private var showResetAlert = false

    private var draftKey: String { "custom_\(fenceType.displayName)" }

    init(fenceType: CustomFenceType, onAddEstimate: ((EstimateSummary) -> Void)? = nil) {
        self.fenceType = fenceType
        self.onAddEstimate = onAddEstimate

        if onAddEstimate == nil,
           let draft = EstimateDraftStore.shared.load(forKey: "custom_\(fenceType.displayName)") {
            _laborRateText = State(initialValue: draft.laborRateText.isEmpty ? String(format: "%.2f", fenceType.laborRatePerFoot) : draft.laborRateText)
            _customerName = State(initialValue: draft.customerName)
            _customerPhone = State(initialValue: draft.customerPhone)
            _jobAddress = State(initialValue: draft.jobAddress)
            _jobNotes = State(initialValue: draft.jobNotes)
            _removalText = State(initialValue: draft.removalText)
            _walkGates = State(initialValue: draft.walkGates)
            _doubleGates = State(initialValue: draft.doubleGates)
            _sections = State(initialValue: EstimateDraftStore.toFenceSections(draft.sections))
        } else {
            _laborRateText = State(initialValue: String(format: "%.2f", fenceType.laborRatePerFoot))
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
                HStack(spacing: 12) {
                    Image(systemName: fenceType.icon)
                        .foregroundStyle(fenceType.color)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fenceType.displayName)
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text(fenceType.category)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }

            Section {
                ForEach($sections) { $section in
                    MeasurementSectionRow(section: $section)
                }
                .onDelete { indices in sections.remove(atOffsets: indices) }

                Button {
                    let idx = sections.count + 1
                    sections.append(FenceSection(label: "Section \(idx)", footage: 0, hasGate: false, gateType: "Walk"))
                } label: {
                    Label("Add Section", systemImage: "plus.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.orange)
                }
            } header: {
                HStack {
                    Text("Measurements")
                    Spacer()
                    Text("\(Int(totalFootage)) ft total")
                        .font(.caption)
                        .foregroundStyle(Theme.orange)
                }
            }

            InlineFenceCostComparison(
                footage: totalFootage,
                currentType: fenceType.displayName,
                heightFeet: fenceType.heightFeet
            )

            Section("Gates") {
                Stepper("Corners: \(corners)", value: $corners, in: 0...20)
                Stepper("Walk Gates: \(walkGates)", value: $walkGates, in: 0...10)
                Stepper("Double Gates: \(doubleGates)", value: $doubleGates, in: 0...10)
            }

            Section {
                HStack {
                    Text("Labor Rate ($/ft)")
                    Spacer()
                    TextField("5.00", text: $laborRateText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                }
                HStack {
                    Text("Removal Footage")
                    Spacer()
                    TextField("0", text: $removalText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                }
            } header: {
                Text("Rates")
            }

            // Price summary
            if !fenceType.postPartID.isEmpty || fenceType.postPrice > 0 {
                Section("Prices Loaded") {
                    if fenceType.postPrice > 0 { priceRow("Post", fenceType.postPrice) }
                    if fenceType.railPrice > 0 { priceRow("Rail", fenceType.railPrice) }
                    if fenceType.picketPrice > 0 { priceRow(fenceType.picketStyle == .panel ? "Panel" : "Picket", fenceType.picketPrice) }
                    if fenceType.postCapPrice > 0 { priceRow("Post Cap", fenceType.postCapPrice) }
                    if fenceType.bracketPrice > 0 { priceRow("Bracket Set", fenceType.bracketPrice) }
                    if fenceType.walkGatePrice > 0 { priceRow("Walk Gate", fenceType.walkGatePrice) }
                    if fenceType.doubleGatePrice > 0 { priceRow("Double Gate", fenceType.doubleGatePrice) }
                }
            }

            Section {
                Button {
                    calculate()
                } label: {
                    HStack {
                        Spacer()
                        Image(systemName: "calculator")
                            .foregroundStyle(.white)
                        Text("Calculate Estimate")
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(totalFootage > 0 ? Theme.orange : Color.gray)
                .disabled(totalFootage <= 0)
            }
        }
        .navigationTitle(fenceType.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $navigateToResult) {
            if let result {
                EstimateResultView(
                    estimate: result,
                    bidCategory: fenceType.displayName
                )
            }
        }
        .keyboardDismissButton()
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
                laborRateText = String(format: "%.2f", fenceType.laborRatePerFoot)
                removalText = ""
                corners = 0
                walkGates = 0
                doubleGates = 0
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
        draft.walkGates = walkGates
        draft.doubleGates = doubleGates
        EstimateDraftStore.shared.save(draft, forKey: draftKey)
    }

    private func clearDraft() {
        EstimateDraftStore.shared.clear(forKey: draftKey)
    }

    @ViewBuilder
    private func priceRow(_ label: String, _ price: Double) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text("$\(String(format: "%.2f", price))")
                .font(.caption)
                .foregroundStyle(.green)
        }
    }

    private func calculate() {
        // Count gates from sections too
        var totalWalk = walkGates
        var totalDD = doubleGates
        for section in sections {
            if section.hasGate {
                if section.gateType == "Walk" { totalWalk += 1 }
                else { totalDD += 1 }
            }
        }

        var modifiedType = fenceType
        if let rate = Double(laborRateText) { modifiedType.laborRatePerFoot = rate }

        let input = CustomFenceCalculator.Inputs(
            totalFootage: totalFootage,
            fenceType: modifiedType,
            corners: corners,
            numberOfRuns: sections.count,
            walkGates: totalWalk,
            doubleGates: totalDD,
            removalFootage: Double(removalText) ?? 0
        )

        let estimate = CustomFenceCalculator.calculate(input)

        let taggedSections = sections.map { s in
            var tagged = s
            tagged.fenceType = fenceType.displayName
            tagged.heightFeet = fenceType.heightFeet
            return tagged
        }
        // Reconstruct with customer info
        result = EstimateSummary(
            fenceDescription: estimate.fenceDescription,
            items: estimate.items,
            laborTotal: estimate.laborTotal,
            removalFootage: Double(removalText) ?? 0,
            customerName: customerName,
            customerPhone: customerPhone,
            jobNotes: jobNotes,
            jobAddress: jobAddress,
            sections: taggedSections
        )

        if let onAddEstimate {
            onAddEstimate(result!)
        } else {
            clearDraft()
            navigateToResult = true
        }
    }
}
