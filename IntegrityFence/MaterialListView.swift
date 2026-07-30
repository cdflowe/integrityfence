import SwiftUI

struct MaterialListView: View {
    let estimate: EstimateSummary

    private var groupedItems: [(category: String, items: [MaterialLineItem])] {
        let grouped = Dictionary(grouping: estimate.items) { $0.category }
        var seen = Set<String>()
        var result: [(String, [MaterialLineItem])] = []
        for item in estimate.items {
            if seen.insert(item.category).inserted {
                result.append((item.category, grouped[item.category] ?? []))
            }
        }
        return result
    }

    @State private var checkedItems: Set<String> = []
    @State private var showShareSheet = false
    @State private var shareURL: URL?
    @State private var expandedCategories: Set<String> = []

    var body: some View {
        List {
            Section {
                HStack {
                    Image(systemName: "cart.fill")
                        .foregroundStyle(Theme.orange)
                        .font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Material Pickup List")
                            .font(.headline)
                        Text(estimate.fenceDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(estimate.items.count) items")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(groupedItems, id: \.category) { group in
                Section {
                    // Category header — tap to expand/collapse
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            if expandedCategories.contains(group.category) {
                                expandedCategories.remove(group.category)
                            } else {
                                expandedCategories.insert(group.category)
                            }
                        }
                    } label: {
                        HStack {
                            Text(group.category)
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(.primary)
                            Text("(\(group.items.count))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            let checkedInGroup = group.items.filter { checkedItems.contains($0.id.uuidString) }.count
                            if checkedInGroup > 0 {
                                Text("\(checkedInGroup)/\(group.items.count)")
                                    .font(.caption2)
                                    .foregroundStyle(.green)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(expandedCategories.contains(group.category) ? 90 : 0))
                        }
                    }
                    .buttonStyle(.plain)

                    if expandedCategories.contains(group.category) {
                        ForEach(group.items) { item in
                            Button {
                                toggleCheck(item)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: checkedItems.contains(item.id.uuidString) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(checkedItems.contains(item.id.uuidString) ? .green : .gray)
                                        .font(.title3)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name)
                                            .font(.subheadline)
                                            .fontWeight(.medium)
                                            .foregroundStyle(.primary)
                                            .strikethrough(checkedItems.contains(item.id.uuidString))
                                        Text("\(fmtQty(item.quantity)) \(item.unit)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Text(fmtQty(item.quantity))
                                        .font(.title3)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(Theme.orange)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Section {
                HStack {
                    Text("Progress")
                        .font(.subheadline)
                    Spacer()
                    Text("\(checkedItems.count) / \(estimate.items.count)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: Double(checkedItems.count), total: Double(max(estimate.items.count, 1)))
                    .tint(.green)
            }

            Section {
                Button {
                    shareURL = generatePickupListFile()
                    if shareURL != nil { showShareSheet = true }
                } label: {
                    HStack {
                        Spacer()
                        Image(systemName: "square.and.arrow.up")
                            .foregroundStyle(.white)
                        Text("Share Pickup List")
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Theme.orange)
            }
        }
        .navigationTitle("Pickup List")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if expandedCategories.isEmpty {
                expandedCategories = Set(groupedItems.map(\.category))
            }
        }
        .sheet(isPresented: $showShareSheet) {
            if let shareURL {
                ShareSheet(items: [shareURL])
            }
        }
    }

    private func toggleCheck(_ item: MaterialLineItem) {
        let key = item.id.uuidString
        if checkedItems.contains(key) {
            checkedItems.remove(key)
        } else {
            checkedItems.insert(key)
        }
    }

    private func fmtQty(_ qty: Double) -> String {
        qty == qty.rounded() ? "\(Int(qty))" : String(format: "%.1f", qty)
    }

    private func generatePickupListFile() -> URL? {
        var text = "MATERIAL PICKUP LIST\n"
        text += "\(CompanyInfo.fullName)\n"
        text += "\(estimate.fenceDescription)\n"
        text += String(repeating: "-", count: 40) + "\n\n"

        for group in groupedItems {
            text += "\(group.category.uppercased())\n"
            for item in group.items {
                let check = checkedItems.contains(item.id.uuidString) ? "[x]" : "[ ]"
                text += "  \(check) \(fmtQty(item.quantity)) \(item.unit) — \(item.name)\n"
            }
            text += "\n"
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("PickupList.txt")
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
