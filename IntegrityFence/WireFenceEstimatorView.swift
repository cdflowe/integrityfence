import SwiftUI

struct WireFenceEstimatorView: View {
    var onAddEstimate: ((EstimateSummary) -> Void)?

    @State private var sections: [FenceSection] = [FenceSection(label: "Section 1", footage: 0, hasGate: false, gateType: "Walk")]
    @State private var rollLengthText: String = "330"
    @State private var costPerRollText: String = ""
    @State private var laborRateText: String = "2.00"
    @State private var removalText = ""
    @State private var customerName = ""
    @State private var customerPhone = ""
    @State private var jobAddress = ""
    @State private var jobNotes = ""
    @State private var result: EstimateSummary?
    @State private var navigateToResult = false
    @State private var selectedCustomerID: UUID?
    @State private var customerStore = CustomerStore.shared
    @State private var showResetAlert = false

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

            Section("Wire Roll") {
                HStack {
                    Text("Roll Length (ft)")
                    Spacer()
                    TextField("330", text: $rollLengthText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                }
                HStack {
                    Text("Cost Per Roll ($)")
                    Spacer()
                    TextField("0.00", text: $costPerRollText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                }

                if totalFootage > 0, let rollLen = Double(rollLengthText), rollLen > 0 {
                    let rollsNeeded = Int(ceil(totalFootage / rollLen))
                    HStack {
                        Text("Rolls Needed")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(rollsNeeded)")
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundStyle(Theme.orange)
                    }
                }
            }

            Section {
                HStack {
                    Text("Labor Rate ($/ft)")
                    Spacer()
                    TextField("2.00", text: $laborRateText)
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
        .navigationTitle("Wire Fence")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $navigateToResult) {
            if let result {
                EstimateResultView(
                    estimate: result,
                    bidCategory: "Wire Fence"
                )
            }
        }
        .keyboardDismissButton()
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
                rollLengthText = "330"
                costPerRollText = ""
                laborRateText = "2.00"
                removalText = ""
                selectedCustomerID = nil
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will clear all fields and reset the estimate. This cannot be undone.")
        }
    }

    private func calculate() {
        let input = WireFenceCalculator.Inputs(
            totalFootage: totalFootage,
            rollLength: Double(rollLengthText) ?? 330,
            costPerRoll: Double(costPerRollText) ?? 0,
            laborRateOverride: Double(laborRateText),
            removalFootage: Double(removalText) ?? 0
        )

        let estimate = WireFenceCalculator.calculate(input)

        let taggedSections = sections.map { s in
            var tagged = s
            tagged.fenceType = "Wire Fence"
            return tagged
        }

        result = EstimateSummary(
            fenceDescription: estimate.fenceDescription,
            items: estimate.items,
            laborTotal: estimate.laborTotal,
            removalFootage: estimate.removalFootage,
            customerName: customerName,
            customerPhone: customerPhone,
            jobNotes: jobNotes,
            jobAddress: jobAddress,
            sections: taggedSections
        )

        if let onAddEstimate {
            onAddEstimate(result!)
        } else {
            navigateToResult = true
        }
    }
}
