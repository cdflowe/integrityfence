import SwiftUI

// MARK: - Custom Fence Types List (Settings)

struct CustomFenceTypeSettingsView: View {
    @State private var store = CustomFenceTypeStore.shared
    @State private var showAddType = false
    @State private var editingType: CustomFenceType?

    var body: some View {
        List {
            if store.types.isEmpty {
                Section {
                    VStack(spacing: 16) {
                        Image(systemName: "square.dashed")
                            .font(.system(size: 48))
                            .foregroundStyle(.tertiary)
                        Text("No Custom Fence Types")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Text("Add vinyl, composite, aluminum, or any other fence type with custom pricing from your supplier.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
            } else {
                // Group by category
                let categories = Array(Set(store.types.map(\.category))).sorted()
                ForEach(categories, id: \.self) { cat in
                    Section {
                        ForEach(store.types.filter({ $0.category == cat })) { ftype in
                            Button {
                                editingType = ftype
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: ftype.icon)
                                        .foregroundStyle(ftype.color)
                                        .font(.title3)
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(ftype.displayName)
                                            .font(.subheadline)
                                            .fontWeight(.medium)
                                            .foregroundStyle(.primary)
                                        HStack(spacing: 8) {
                                            Text("$\(String(format: "%.2f", ftype.laborRatePerFoot))/ft labor")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                            if ftype.picketPrice > 0 {
                                                Text("$\(String(format: "%.2f", ftype.picketPrice))/\(ftype.picketStyle == .panel ? "panel" : "picket")")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    Spacer()
                                    let priceCount = [ftype.postPrice, ftype.railPrice, ftype.picketPrice, ftype.postCapPrice, ftype.bracketPrice].filter { $0 > 0 }.count
                                    Text("\(priceCount) prices")
                                        .font(.caption2)
                                        .foregroundStyle(priceCount > 0 ? .green : .red)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.delete(ftype)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    } header: {
                        HStack(spacing: 6) {
                            Image(systemName: store.types.first(where: { $0.category == cat })?.icon ?? "square.dashed")
                                .font(.caption)
                                .foregroundStyle(store.types.first(where: { $0.category == cat })?.color ?? .gray)
                            Text(cat)
                        }
                    }
                }
            }

            // Refresh prices button
            if !store.types.isEmpty {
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
                } footer: {
                    Text("Pull latest prices from your uploaded price list for all custom fence types.")
                }
            }
        }
        .navigationTitle("Document Fence Types")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddType = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(Theme.orange)
                        .font(.title3)
                }
            }
        }
        .sheet(isPresented: $showAddType) {
            EditCustomFenceTypeSheet(type: nil) { newType in
                store.add(newType)
            }
        }
        .sheet(item: $editingType) { ftype in
            EditCustomFenceTypeSheet(type: ftype) { updated in
                store.update(updated)
            }
        }
    }
}

// MARK: - Edit / Add Custom Fence Type Sheet

struct EditCustomFenceTypeSheet: View {
    let type: CustomFenceType?
    let onSave: (CustomFenceType) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var category: String
    @State private var heightText: String
    @State private var sectionWidthText: String
    @State private var railsText: String
    @State private var picketStyle: CustomFenceType.PicketStyle
    @State private var picketsPerSectionText: String
    @State private var laborRateText: String
    @State private var concreteText: String

    // Part IDs
    @State private var postPartID: String
    @State private var railPartID: String
    @State private var picketPartID: String
    @State private var postCapPartID: String
    @State private var bracketPartID: String
    @State private var walkGatePartID: String
    @State private var doubleGatePartID: String
    @State private var gateHingePartID: String
    @State private var gateLatchPartID: String

    // Manual prices
    @State private var postPriceText: String
    @State private var railPriceText: String
    @State private var picketPriceText: String
    @State private var postCapPriceText: String
    @State private var bracketPriceText: String
    @State private var walkGatePriceText: String
    @State private var doubleGatePriceText: String
    @State private var gateHingePriceText: String
    @State private var gateLatchPriceText: String

    static let categoryOptions = ["Vinyl", "Composite", "Aluminum", "Wood", "Chain Link", "Iron", "Other"]

    init(type: CustomFenceType?, onSave: @escaping (CustomFenceType) -> Void) {
        self.type = type
        self.onSave = onSave
        let t = type ?? CustomFenceType(name: "", category: "Vinyl")
        _name = State(initialValue: t.name)
        _category = State(initialValue: t.category.isEmpty ? "Vinyl" : t.category)
        _heightText = State(initialValue: "\(t.heightFeet)")
        _sectionWidthText = State(initialValue: String(format: "%.0f", t.sectionWidth))
        _railsText = State(initialValue: "\(t.railsPerSection)")
        _picketStyle = State(initialValue: t.picketStyle)
        _picketsPerSectionText = State(initialValue: "\(t.picketsPerSection)")
        _laborRateText = State(initialValue: String(format: "%.2f", t.laborRatePerFoot))
        _concreteText = State(initialValue: String(format: "%.1f", t.concretePerPost))
        _postPartID = State(initialValue: t.postPartID)
        _railPartID = State(initialValue: t.railPartID)
        _picketPartID = State(initialValue: t.picketPartID)
        _postCapPartID = State(initialValue: t.postCapPartID)
        _bracketPartID = State(initialValue: t.bracketPartID)
        _walkGatePartID = State(initialValue: t.walkGatePartID)
        _doubleGatePartID = State(initialValue: t.doubleGatePartID)
        _gateHingePartID = State(initialValue: t.gateHingePartID)
        _gateLatchPartID = State(initialValue: t.gateLatchPartID)
        _postPriceText = State(initialValue: t.postPrice > 0 ? String(format: "%.2f", t.postPrice) : "")
        _railPriceText = State(initialValue: t.railPrice > 0 ? String(format: "%.2f", t.railPrice) : "")
        _picketPriceText = State(initialValue: t.picketPrice > 0 ? String(format: "%.2f", t.picketPrice) : "")
        _postCapPriceText = State(initialValue: t.postCapPrice > 0 ? String(format: "%.2f", t.postCapPrice) : "")
        _bracketPriceText = State(initialValue: t.bracketPrice > 0 ? String(format: "%.2f", t.bracketPrice) : "")
        _walkGatePriceText = State(initialValue: t.walkGatePrice > 0 ? String(format: "%.2f", t.walkGatePrice) : "")
        _doubleGatePriceText = State(initialValue: t.doubleGatePrice > 0 ? String(format: "%.2f", t.doubleGatePrice) : "")
        _gateHingePriceText = State(initialValue: t.gateHingePrice > 0 ? String(format: "%.2f", t.gateHingePrice) : "")
        _gateLatchPriceText = State(initialValue: t.gateLatchPrice > 0 ? String(format: "%.2f", t.gateLatchPrice) : "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Fence Type") {
                    TextField("Name (e.g. 6' Vinyl Privacy)", text: $name)
                    Picker("Category", selection: $category) {
                        ForEach(Self.categoryOptions, id: \.self) { Text($0).tag($0) }
                    }
                    HStack {
                        Text("Height (ft)")
                        Spacer()
                        TextField("6", text: $heightText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 60)
                    }
                }

                Section("Structure") {
                    HStack {
                        Text("Section Width (ft)")
                        Spacer()
                        TextField("8", text: $sectionWidthText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 60)
                    }
                    HStack {
                        Text("Rails Per Section")
                        Spacer()
                        TextField("0", text: $railsText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 60)
                    }
                    Picker("Picket/Panel Style", selection: $picketStyle) {
                        ForEach(CustomFenceType.PicketStyle.allCases, id: \.self) {
                            Text($0.rawValue).tag($0)
                        }
                    }
                    if picketStyle == .panel || picketStyle == .horizontal {
                        HStack {
                            Text("\(picketStyle == .panel ? "Panels" : "Pickets") Per Section")
                            Spacer()
                            TextField("1", text: $picketsPerSectionText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 60)
                        }
                    }
                    HStack {
                        Text("Concrete Bags Per Post")
                        Spacer()
                        TextField("1.0", text: $concreteText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 60)
                    }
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
                } header: {
                    Text("Labor")
                } footer: {
                    Text("Per linear foot. Gate labor ($50/walk, $100/double) is added automatically.")
                }

                Section {
                    partPriceRow("Post", partID: $postPartID, price: $postPriceText)
                    partPriceRow("Rail", partID: $railPartID, price: $railPriceText)
                    partPriceRow("Panel/Picket", partID: $picketPartID, price: $picketPriceText)
                    partPriceRow("Post Cap", partID: $postCapPartID, price: $postCapPriceText)
                    partPriceRow("Bracket Set", partID: $bracketPartID, price: $bracketPriceText)
                } header: {
                    Text("Parts & Prices")
                } footer: {
                    Text("Enter Part IDs from the pricing spreadsheet (e.g. VL-001) to pull prices automatically, or enter prices manually.")
                }

                Section("Gate Parts & Prices") {
                    partPriceRow("Walk Gate", partID: $walkGatePartID, price: $walkGatePriceText)
                    partPriceRow("Double Gate", partID: $doubleGatePartID, price: $doubleGatePriceText)
                    partPriceRow("Gate Hinge", partID: $gateHingePartID, price: $gateHingePriceText)
                    partPriceRow("Gate Latch", partID: $gateLatchPartID, price: $gateLatchPriceText)
                }

                Section {
                    Button {
                        save()
                    } label: {
                        HStack {
                            Spacer()
                            Text(type == nil ? "Add Fence Type" : "Save Changes")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(name.isEmpty ? Color.gray : Theme.orange)
                    .disabled(name.isEmpty)
                }
            }
            .navigationTitle(type == nil ? "Add Fence Type" : "Edit Fence Type")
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

    @ViewBuilder
    private func partPriceRow(_ label: String, partID: Binding<String>, price: Binding<String>) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text(label)
                    .font(.subheadline)
                Spacer()
                TextField("Part ID", text: partID)
                    .font(.caption.monospaced())
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
                    .foregroundStyle(Theme.orange)
            }
            HStack {
                Text("Price $")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                TextField("0.00", text: price)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
                    .font(.subheadline)
            }
        }
    }

    private func save() {
        var ft = type ?? CustomFenceType(name: "", category: "Vinyl")
        ft.name = name
        ft.category = category
        ft.heightFeet = Int(heightText) ?? 6
        ft.sectionWidth = Double(sectionWidthText) ?? 8.0
        ft.railsPerSection = Int(railsText) ?? 0
        ft.picketStyle = picketStyle
        ft.picketsPerSection = Int(picketsPerSectionText) ?? 1
        ft.laborRatePerFoot = Double(laborRateText) ?? 5.00
        ft.concretePerPost = Double(concreteText) ?? 1.0

        ft.postPartID = postPartID
        ft.railPartID = railPartID
        ft.picketPartID = picketPartID
        ft.postCapPartID = postCapPartID
        ft.bracketPartID = bracketPartID
        ft.walkGatePartID = walkGatePartID
        ft.doubleGatePartID = doubleGatePartID
        ft.gateHingePartID = gateHingePartID
        ft.gateLatchPartID = gateLatchPartID

        ft.postPrice = Double(postPriceText) ?? 0
        ft.railPrice = Double(railPriceText) ?? 0
        ft.picketPrice = Double(picketPriceText) ?? 0
        ft.postCapPrice = Double(postCapPriceText) ?? 0
        ft.bracketPrice = Double(bracketPriceText) ?? 0
        ft.walkGatePrice = Double(walkGatePriceText) ?? 0
        ft.doubleGatePrice = Double(doubleGatePriceText) ?? 0
        ft.gateHingePrice = Double(gateHingePriceText) ?? 0
        ft.gateLatchPrice = Double(gateLatchPriceText) ?? 0

        // Try to pull prices from part IDs if manual price is empty
        let store = CustomFenceTypeStore.shared
        if ft.postPrice == 0 { ft.postPrice = store.priceForPartID(ft.postPartID) }
        if ft.railPrice == 0 { ft.railPrice = store.priceForPartID(ft.railPartID) }
        if ft.picketPrice == 0 { ft.picketPrice = store.priceForPartID(ft.picketPartID) }
        if ft.postCapPrice == 0 { ft.postCapPrice = store.priceForPartID(ft.postCapPartID) }
        if ft.bracketPrice == 0 { ft.bracketPrice = store.priceForPartID(ft.bracketPartID) }
        if ft.walkGatePrice == 0 { ft.walkGatePrice = store.priceForPartID(ft.walkGatePartID) }
        if ft.doubleGatePrice == 0 { ft.doubleGatePrice = store.priceForPartID(ft.doubleGatePartID) }
        if ft.gateHingePrice == 0 { ft.gateHingePrice = store.priceForPartID(ft.gateHingePartID) }
        if ft.gateLatchPrice == 0 { ft.gateLatchPrice = store.priceForPartID(ft.gateLatchPartID) }

        onSave(ft)
        dismiss()
    }
}

#Preview {
    NavigationStack {
        CustomFenceTypeSettingsView()
    }
}
