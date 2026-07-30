import Foundation
import UIKit
import SwiftUI

enum PreferredMaps: String, CaseIterable {
    case apple = "Apple Maps"
    case google = "Google Maps"
}

/// Open an address in the user's preferred maps app (set in Settings)
func openAddressInMaps(_ address: String) {
    guard !address.isEmpty,
          let encoded = address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
    else { return }
    let urlString: String
    switch AppSettings.shared.preferredMaps {
    case .apple:
        urlString = "https://maps.apple.com/?q=\(encoded)"
    case .google:
        urlString = "https://maps.google.com/?q=\(encoded)"
    }
    if let url = URL(string: urlString) {
        UIApplication.shared.open(url)
    }
}

@Observable
class AppSettings {
    static let shared = AppSettings()

    var taxRate: Double = 9.75
    var defaultMarginPercent: Double = 30.0
    var defaultChainLinkLaborRate: Double = 4.00
    var removalRatePerFoot: Double = 3.00
    var removalCrewRate: Double = 2.00
    var removalMarginRate: Double = 1.00
    var disposalCostPerLoad: Double = 150.00
    var feetPerDisposalLoad: Double = 200.0
    var baseProfitMargin: Double = 20.0

    /// Hours before a lead without an estimate is flagged as overdue
    var leadResponseTimeHours: Double {
        get { UserDefaults.standard.object(forKey: "leadResponseTimeHours") as? Double ?? 24.0 }
        set { UserDefaults.standard.set(newValue, forKey: "leadResponseTimeHours") }
    }

    var companyName: String {
        get { UserDefaults.standard.string(forKey: "companyName") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "companyName") }
    }
    var companyTagline: String {
        get { UserDefaults.standard.string(forKey: "companyTagline") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "companyTagline") }
    }

    var preferredMaps: PreferredMaps {
        get {
            let raw = UserDefaults.standard.string(forKey: "preferredMaps") ?? "google"
            return PreferredMaps(rawValue: raw) ?? .google
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "preferredMaps")
        }
    }

    private let key = "appSettings"

    init() { load() }

    func save() {
        let data: [String: Double] = [
            "taxRate": taxRate,
            "defaultMarginPercent": defaultMarginPercent,
            "defaultChainLinkLaborRate": defaultChainLinkLaborRate,
            "removalRatePerFoot": removalRatePerFoot,
            "removalCrewRate": removalCrewRate,
            "removalMarginRate": removalMarginRate,
            "disposalCostPerLoad": disposalCostPerLoad,
            "feetPerDisposalLoad": feetPerDisposalLoad,
            "baseProfitMargin": baseProfitMargin,
        ]
        if let encoded = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(encoded, forKey: key)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: Double].self, from: data)
        else { return }
        taxRate = decoded["taxRate"] ?? 9.75
        defaultMarginPercent = decoded["defaultMarginPercent"] ?? 30.0
        defaultChainLinkLaborRate = decoded["defaultChainLinkLaborRate"] ?? 4.00
        removalRatePerFoot = decoded["removalRatePerFoot"] ?? 3.00
        removalCrewRate = decoded["removalCrewRate"] ?? 2.00
        removalMarginRate = decoded["removalMarginRate"] ?? 1.00
        disposalCostPerLoad = decoded["disposalCostPerLoad"] ?? 150.00
        feetPerDisposalLoad = decoded["feetPerDisposalLoad"] ?? 200.0
        baseProfitMargin = decoded["baseProfitMargin"] ?? 20.0
    }
}

enum CompanyInfo {
    static var name: String {
        let n = AppSettings.shared.companyName
        return n.isEmpty ? "Your Company" : n
    }
    static var fullName: String {
        let n = AppSettings.shared.companyName
        return n.isEmpty ? "Your Company" : n
    }
    static var tagline: String {
        AppSettings.shared.companyTagline
    }
}

struct MaterialLineItem: Identifiable {
    let id = UUID()
    let category: String
    let name: String
    let quantity: Double
    let unit: String
    let unitPrice: Double
    var extendedPrice: Double { (quantity * unitPrice * 100).rounded() / 100 }
}

struct EstimateSummary {
    let fenceDescription: String
    let items: [MaterialLineItem]
    let laborTotal: Double
    let removalFootage: Double
    let customerName: String
    let customerPhone: String
    let jobNotes: String
    let jobAddress: String
    let sections: [FenceSection]

    init(fenceDescription: String, items: [MaterialLineItem], laborTotal: Double, removalFootage: Double,
         customerName: String = "", customerPhone: String = "", jobNotes: String = "", jobAddress: String = "", sections: [FenceSection] = []) {
        self.fenceDescription = fenceDescription
        self.items = items
        self.laborTotal = laborTotal
        self.removalFootage = removalFootage
        self.customerName = customerName
        self.customerPhone = customerPhone
        self.jobNotes = jobNotes
        self.jobAddress = jobAddress
        self.sections = sections
    }

    var taxRate: Double { AppSettings.shared.taxRate / 100.0 }

    var materialSubtotal: Double {
        items.reduce(0) { $0 + $1.extendedPrice }
    }

    var salesTax: Double {
        (materialSubtotal * taxRate * 100).rounded() / 100
    }

    var materialTotal: Double {
        materialSubtotal + salesTax
    }

    var removalCrewPay: Double {
        removalFootage * AppSettings.shared.removalCrewRate
    }

    var removalMargin: Double {
        removalFootage * AppSettings.shared.removalMarginRate
    }

    var removalTotal: Double {
        removalFootage * AppSettings.shared.removalRatePerFoot
    }

    var disposalLoads: Int {
        guard removalFootage > 0 else { return 0 }
        return max(1, Int(ceil(removalFootage / AppSettings.shared.feetPerDisposalLoad)))
    }

    var disposalCost: Double {
        Double(disposalLoads) * AppSettings.shared.disposalCostPerLoad
    }

    var removalWithDisposal: Double {
        removalTotal + disposalCost
    }

    var grandTotal: Double {
        materialTotal + laborTotal + removalWithDisposal
    }
}

struct FenceSection: Identifiable {
    let id = UUID()
    var label: String
    var footage: Double
    var hasGate: Bool
    var gateType: String
    var fenceType: String = ""
    var heightFeet: Int = 6
}

enum GateSwing: String, CaseIterable, Identifiable, Codable {
    case swingIn = "Swing In"
    case swingOut = "Swing Out"
    var id: String { rawValue }
    var label: String { rawValue }
    var shortLabel: String {
        switch self {
        case .swingIn: return "In"
        case .swingOut: return "Out"
        }
    }
}

enum ChainLinkColor: String, CaseIterable, Identifiable {
    case black = "Black"
    case galvanized = "Galvanized"
    var id: String { rawValue }
}

enum FenceHeight: Int, CaseIterable, Identifiable {
    case four = 4
    case five = 5
    case six = 6
    var id: Int { rawValue }
    var label: String { "\(rawValue)'" }
    var tensionBandsPerRun: Int { rawValue - 1 }
}

enum WoodFenceStyle: String, CaseIterable, Identifiable {
    case pinePrivacy6 = "6' Pine Privacy"
    case cedarPrivacy6 = "6' Cedar Privacy"
    case shadowbox = "6' Shadowbox"
    case horizontalCedar6 = "6' Horizontal Cedar"
    case capAndTrim = "6' Cedar Cap & Trim"
    case pinePrivacy8 = "8' Pine Privacy"
    case cedarPrivacy8 = "8' Cedar Privacy"
    case horizontalCedar8 = "8' Horizontal Cedar"
    var id: String { rawValue }

    var laborRatePerFoot: Double {
        switch self {
        case .pinePrivacy6, .cedarPrivacy6: return 4.50
        case .shadowbox: return 4.75
        case .horizontalCedar6: return 5.50
        case .capAndTrim: return 5.00
        case .pinePrivacy8, .cedarPrivacy8: return 5.50
        case .horizontalCedar8: return 5.50
        }
    }

    var sectionWidth: Double {
        switch self {
        case .horizontalCedar6, .horizontalCedar8: return 6.0
        default: return 8.0
        }
    }

    var railsPerSection: Int {
        switch self {
        case .pinePrivacy8, .cedarPrivacy8: return 4
        case .horizontalCedar6, .horizontalCedar8: return 1
        default: return 3
        }
    }

    var isCedar: Bool {
        switch self {
        case .pinePrivacy6, .pinePrivacy8: return false
        default: return true
        }
    }

    var is8Foot: Bool {
        switch self {
        case .pinePrivacy8, .cedarPrivacy8, .horizontalCedar8: return true
        default: return false
        }
    }

    var isHorizontal: Bool {
        switch self {
        case .horizontalCedar6, .horizontalCedar8: return true
        default: return false
        }
    }
}

// MARK: - Inline Fence Cost Comparison

struct InlineFenceCostComparison: View {
    let footage: Double
    let currentType: String
    let heightFeet: Int
    @State private var expanded = false

    struct CostItem: Identifiable {
        let id = UUID()
        let name: String
        let category: String
        let total: Double
        let isCurrent: Bool
    }

    private var items: [CostItem] {
        guard footage > 0 else { return [] }
        var results: [CostItem] = []

        for style in WoodFenceStyle.allCases {
            let h = style.is8Foot ? 8 : 6
            guard h == heightFeet else { continue }
            let est = WoodFenceCalculator.calculate(
                WoodFenceCalculator.Inputs(totalFootage: footage, style: style)
            )
            results.append(CostItem(
                name: style.rawValue, category: "Wood",
                total: est.grandTotal, isCurrent: style.rawValue == currentType
            ))
        }

        if let fh = FenceHeight(rawValue: heightFeet) {
            for color in ChainLinkColor.allCases {
                let name = "\(fh.label) \(color.rawValue) Chain Link"
                let est = ChainLinkCalculator.calculate(
                    ChainLinkCalculator.Inputs(totalFootage: footage, height: fh, color: color, endPosts: 2)
                )
                results.append(CostItem(
                    name: name, category: "Chain Link",
                    total: est.grandTotal, isCurrent: name == currentType
                ))
            }
        }

        for ft in CustomFenceTypeStore.shared.types where ft.heightFeet == heightFeet {
            let est = CustomFenceCalculator.calculate(
                CustomFenceCalculator.Inputs(totalFootage: footage, fenceType: ft)
            )
            results.append(CostItem(
                name: ft.displayName, category: ft.category,
                total: est.grandTotal, isCurrent: ft.displayName == currentType
            ))
        }

        return results.sorted { $0.total < $1.total }
    }

    var body: some View {
        if footage > 0 {
            Section {
                Button {
                    withAnimation { expanded.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chart.bar.fill")
                            .foregroundStyle(.purple)
                        Text("Compare \(heightFeet)' Fence Costs — \(Int(footage)) ft")
                            .font(.subheadline)
                            .fontWeight(.medium)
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
                    let list = items
                    if list.isEmpty {
                        Text("No fence types configured for \(heightFeet)' height")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(list) { item in
                            HStack(spacing: 8) {
                                if item.isCurrent {
                                    Image(systemName: "arrowtriangle.right.fill")
                                        .font(.system(size: 8))
                                        .foregroundStyle(Theme.orange)
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name)
                                        .font(.caption)
                                        .fontWeight(item.isCurrent ? .bold : .regular)
                                    Text(item.category)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.tertiary)
                                }
                                Spacer()
                                Text("$\(item.total, specifier: "%.0f")")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(item.isCurrent ? Theme.orange : .primary)
                            }
                            .padding(.vertical, 1)
                            .listRowBackground(item.isCurrent ? Theme.orange.opacity(0.06) : nil)
                        }
                        Text("Base costs for \(Int(footage)) ft, no gates or removal")
                            .font(.system(size: 9))
                            .foregroundStyle(.quaternary)
                    }
                }
            }
        }
    }
}
