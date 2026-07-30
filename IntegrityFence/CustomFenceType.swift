import Foundation
import SwiftUI

// MARK: - Custom Fence Type Model

struct CustomFenceType: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String                    // e.g. "6' Vinyl Privacy"
    var category: String                // e.g. "Vinyl", "Composite", "Aluminum"
    var heightFeet: Int = 6
    var sectionWidth: Double = 8.0      // feet between posts
    var railsPerSection: Int = 0        // 0 for panel-based systems
    var picketStyle: PicketStyle = .panel
    var picketsPerSection: Int = 1      // panels: 1 per section, pickets: calculated
    var laborRatePerFoot: Double = 5.00
    var concretePerPost: Double = 1.0   // bags per post
    var overagePickets: Double = 0.07   // 7%
    var overageRails: Double = 0.05     // 5%
    var overageNails: Double = 0.05     // 5%

    // Part IDs from Master Parts List
    var postPartID: String = ""         // e.g. "VL-001"
    var railPartID: String = ""         // e.g. "VL-004"
    var picketPartID: String = ""       // e.g. "VL-006"
    var postCapPartID: String = ""      // e.g. "VL-008"
    var bracketPartID: String = ""      // e.g. "VL-014"
    var walkGatePartID: String = ""     // e.g. "VL-009"
    var doubleGatePartID: String = ""   // e.g. "VL-010"
    var gateHingePartID: String = ""    // e.g. "VL-011"
    var gateLatchPartID: String = ""    // e.g. "VL-012"

    // Prices (loaded from PriceStore or manually set)
    var postPrice: Double = 0
    var railPrice: Double = 0
    var picketPrice: Double = 0
    var postCapPrice: Double = 0
    var bracketPrice: Double = 0
    var walkGatePrice: Double = 0
    var doubleGatePrice: Double = 0
    var gateHingePrice: Double = 0
    var gateLatchPrice: Double = 0

    var isBuiltIn: Bool = false

    enum PicketStyle: String, Codable, CaseIterable {
        case panel = "Panel"            // 1 panel per section (vinyl, composite, aluminum)
        case individual = "Individual"  // individual pickets (wood-style, inches/5.5)
        case horizontal = "Horizontal"  // horizontal boards per section
    }

    var displayName: String {
        if name.isEmpty { return "\(heightFeet)' \(category)" }
        return name
    }

    var icon: String {
        switch category.lowercased() {
        case "vinyl": return "square.grid.3x3.fill"
        case "composite": return "square.stack.3d.up.fill"
        case "aluminum": return "line.3.horizontal"
        case "wood": return "tree.fill"
        case "chain link": return "circle.grid.cross.fill"
        default: return "square.dashed"
        }
    }

    var color: Color {
        switch category.lowercased() {
        case "vinyl": return .blue
        case "composite": return .brown
        case "aluminum": return .gray
        case "wood": return .orange
        case "chain link": return .green
        default: return .purple
        }
    }
}

// MARK: - Custom Fence Type Store

@Observable
class CustomFenceTypeStore {
    static let shared = CustomFenceTypeStore()
    var types: [CustomFenceType] = []
    private let key = "customFenceTypes"

    init() { load() }

    func add(_ type: CustomFenceType) {
        types.append(type)
        persist()
    }

    func update(_ type: CustomFenceType) {
        if let idx = types.firstIndex(where: { $0.id == type.id }) {
            types[idx] = type
            persist()
        }
    }

    func delete(_ type: CustomFenceType) {
        types.removeAll { $0.id == type.id }
        persist()
    }

    func deleteAll() {
        types.removeAll()
        persist()
    }

    /// Normalize a part ID so "CT-07" and "CT-007" both become "CT-007"
    static func normalizeCustomPartID(_ partID: String) -> String {
        guard let dashIdx = partID.lastIndex(of: "-") else { return partID }
        let prefix = partID[...dashIdx]
        let suffix = partID[partID.index(after: dashIdx)...]
        guard let num = Int(suffix) else { return partID }
        return "\(prefix)\(String(format: "%03d", num))"
    }

    /// Look up price for a part ID from the uploaded price list
    func priceForPartID(_ partID: String) -> Double {
        guard !partID.isEmpty else { return 0 }
        let store = PriceStore.shared

        // Check wood prices
        let w = store.wood
        let woodMap: [String: Double] = [
            "WD-001": w.post4x4x8, "WD-002": w.post5x5x8,
            "WD-003": w.post4x4x12, "WD-004": w.post6x6x12,
            "WD-005": w.pinePicket6, "WD-006": w.cedarPicket6,
            "WD-007": w.pinePicket8, "WD-008": w.cedarPicket8,
            "WD-009": w.pineRail, "WD-010": w.cedarRail8,
            "WD-011": w.cedarRail10, "WD-012": w.cedarCap2x6x16,
            "WD-013": w.cedarTrim1x4, "WD-014": w.deckScrewsPerLb,
            "WD-015": w.nail175, "WD-016": w.nail3,
            "WD-017": w.lagScrew, "WD-018": w.concrete80lb,
            "WD-019": w.hingeSet, "WD-020": w.latch,
            "WD-021": w.dropRod,
        ]
        let normalized = Self.normalizeCustomPartID(partID)
        if let price = woodMap[normalized], price > 0 { return price }

        // Check uploaded custom prices stored by part ID (try both original and normalized)
        let price = UserDefaults.standard.double(forKey: "customPartPrice_\(partID)")
        if price > 0 { return price }
        if normalized != partID {
            let normPrice = UserDefaults.standard.double(forKey: "customPartPrice_\(normalized)")
            if normPrice > 0 { return normPrice }
        }

        return 0
    }

    /// Update prices from the uploaded price list for all custom types
    func refreshPricesFromStore() {
        for i in types.indices {
            if !types[i].postPartID.isEmpty {
                let p = priceForPartID(types[i].postPartID)
                if p > 0 { types[i].postPrice = p }
            }
            if !types[i].railPartID.isEmpty {
                let p = priceForPartID(types[i].railPartID)
                if p > 0 { types[i].railPrice = p }
            }
            if !types[i].picketPartID.isEmpty {
                let p = priceForPartID(types[i].picketPartID)
                if p > 0 { types[i].picketPrice = p }
            }
            if !types[i].postCapPartID.isEmpty {
                let p = priceForPartID(types[i].postCapPartID)
                if p > 0 { types[i].postCapPrice = p }
            }
            if !types[i].bracketPartID.isEmpty {
                let p = priceForPartID(types[i].bracketPartID)
                if p > 0 { types[i].bracketPrice = p }
            }
            if !types[i].walkGatePartID.isEmpty {
                let p = priceForPartID(types[i].walkGatePartID)
                if p > 0 { types[i].walkGatePrice = p }
            }
            if !types[i].doubleGatePartID.isEmpty {
                let p = priceForPartID(types[i].doubleGatePartID)
                if p > 0 { types[i].doubleGatePrice = p }
            }
            if !types[i].gateHingePartID.isEmpty {
                let p = priceForPartID(types[i].gateHingePartID)
                if p > 0 { types[i].gateHingePrice = p }
            }
            if !types[i].gateLatchPartID.isEmpty {
                let p = priceForPartID(types[i].gateLatchPartID)
                if p > 0 { types[i].gateLatchPrice = p }
            }
        }
        persist()
    }

    /// Import custom fence type definitions from a parsed Excel sheet
    func importFromExcel(rows: [[String]]) {
        // Expected columns: Name, Category, Height, SectionWidth, RailsPerSection,
        // PicketStyle, PicketsPerSection, LaborRate, PostPartID, RailPartID,
        // PicketPartID, PostCapPartID, BracketPartID, WalkGatePartID,
        // DoubleGatePartID, GateHingePartID, GateLatchPartID
        for row in rows.dropFirst() { // skip header
            guard row.count >= 11 else { continue }
            let name = row[0].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }

            // Don't duplicate existing types
            if types.contains(where: { $0.name == name }) { continue }

            let styleStr = row[5].trimmingCharacters(in: .whitespaces).lowercased()
            let pStyle: CustomFenceType.PicketStyle = styleStr.contains("panel") ? .panel :
                             styleStr.contains("horiz") ? .horizontal : .individual
            var ft = CustomFenceType(
                name: name,
                category: row[1].trimmingCharacters(in: .whitespaces),
                heightFeet: Int(Double(row[2]) ?? 6),
                sectionWidth: Double(row[3]) ?? 8.0,
                railsPerSection: Int(Double(row[4]) ?? 0),
                picketStyle: pStyle
            )
            ft.picketsPerSection = Int(Double(row[6]) ?? 1)
            ft.laborRatePerFoot = Double(row[7]) ?? 5.00
            ft.postPartID = row[8].trimmingCharacters(in: .whitespaces)
            ft.railPartID = row[9].trimmingCharacters(in: .whitespaces)
            ft.picketPartID = row[10].trimmingCharacters(in: .whitespaces)

            if row.count > 11 { ft.postCapPartID = row[11].trimmingCharacters(in: .whitespaces) }
            if row.count > 12 { ft.bracketPartID = row[12].trimmingCharacters(in: .whitespaces) }
            if row.count > 13 { ft.walkGatePartID = row[13].trimmingCharacters(in: .whitespaces) }
            if row.count > 14 { ft.doubleGatePartID = row[14].trimmingCharacters(in: .whitespaces) }
            if row.count > 15 { ft.gateHingePartID = row[15].trimmingCharacters(in: .whitespaces) }
            if row.count > 16 { ft.gateLatchPartID = row[16].trimmingCharacters(in: .whitespaces) }

            // Load prices from store
            ft.postPrice = priceForPartID(ft.postPartID)
            ft.railPrice = priceForPartID(ft.railPartID)
            ft.picketPrice = priceForPartID(ft.picketPartID)
            ft.postCapPrice = priceForPartID(ft.postCapPartID)
            ft.bracketPrice = priceForPartID(ft.bracketPartID)
            ft.walkGatePrice = priceForPartID(ft.walkGatePartID)
            ft.doubleGatePrice = priceForPartID(ft.doubleGatePartID)
            ft.gateHingePrice = priceForPartID(ft.gateHingePartID)
            ft.gateLatchPrice = priceForPartID(ft.gateLatchPartID)

            types.append(ft)
        }
        persist()
    }

    /// Import fence types from BOM sheets (same format as Wood BOM / Chain Link BOM)
    /// BOM format: Type name alone in col A, then part rows with Part# in col B
    func importFromBOMSheets(_ sheets: [XLSXSheet], laborRates: [String: Double]) {
        for sheet in sheets {
            let sheetName = sheet.name.lowercased()
            guard sheetName.contains("bom") else { continue }

            // Skip Wood BOM and Chain Link BOM — those are handled by built-in calculators
            if sheetName.contains("wood") || sheetName.contains("chain") { continue }

            // Determine category from sheet name (e.g. "Vinyl BOM" → "Vinyl")
            let category = sheet.name
                .replacingOccurrences(of: "BOM", with: "")
                .replacingOccurrences(of: "bom", with: "")
                .trimmingCharacters(in: .whitespaces)
            guard !category.isEmpty else { continue }

            var currentTypeName = ""
            var currentPostPartID = ""
            var currentRailPartID = ""
            var currentPicketPartID = ""
            var currentPostCapPartID = ""
            var currentBracketPartID = ""
            var currentGatePartIDs: (walk: String, dd: String, hinge: String, latch: String) = ("", "", "", "")
            var railsPerSection = 0
            var sectionWidth = 8.0
            var picketStyle: CustomFenceType.PicketStyle = .panel
            var picketsPerSection = 1
            var concretePerPost = 1.0
            var heightFeet = 6
            var laborRate = 5.0

            for row in sheet.rows {
                guard !row.isEmpty else { continue }
                let col0 = row[0].trimmingCharacters(in: .whitespaces)

                // Check if col B (index 1) exists and what it contains
                let col1 = row.count > 1 ? row[1].trimmingCharacters(in: .whitespaces) : ""

                // Detect type header: col A has text, col B is empty or doesn't have a Part#
                // Headers look like: "6' Vinyl Privacy" with nothing else in the row
                let isHeader = !col0.isEmpty
                    && col0 != "Part #" && col0 != "Part#"
                    && !col0.hasPrefix("VL-") && !col0.hasPrefix("CP-") && !col0.hasPrefix("AL-")
                    && !col0.hasPrefix("WD-") && !col0.hasPrefix("CH-")
                    && (col1.isEmpty || col1 == "Part #" || col1 == "Part#")
                    && col0.count > 2  // not just a stray character

                // Also detect: non-empty col A where the rest of the row is empty
                let restEmpty = row.dropFirst().allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
                let isStandaloneHeader = !col0.isEmpty && restEmpty && col0.count > 2
                    && col0 != "Part #" && !col0.contains("-")

                if isHeader || isStandaloneHeader {
                    // If col1 is "Part #" this is a sub-header row, skip it
                    if col1 == "Part #" || col1 == "Part#" { continue }

                    // Save previous type if we have one
                    if !currentTypeName.isEmpty {
                        saveTypeFromBOM(
                            name: currentTypeName, category: category,
                            heightFeet: heightFeet, sectionWidth: sectionWidth,
                            railsPerSection: railsPerSection, picketStyle: picketStyle,
                            picketsPerSection: picketsPerSection, concretePerPost: concretePerPost,
                            postPartID: currentPostPartID, railPartID: currentRailPartID,
                            picketPartID: currentPicketPartID, postCapPartID: currentPostCapPartID,
                            bracketPartID: currentBracketPartID, gatePartIDs: currentGatePartIDs,
                            laborRates: laborRates, explicitLaborRate: laborRate
                        )
                    }

                    currentTypeName = col0
                    // Reset for new type
                    currentPostPartID = ""; currentRailPartID = ""; currentPicketPartID = ""
                    currentPostCapPartID = ""; currentBracketPartID = ""
                    currentGatePartIDs = ("", "", "", "")
                    railsPerSection = 0; picketStyle = .panel; picketsPerSection = 1
                    concretePerPost = 1.0; sectionWidth = 8.0; laborRate = 5.0

                    // Parse height from name
                    if col0.contains("4'") || col0.contains("4 ft") { heightFeet = 4 }
                    else if col0.contains("5'") || col0.contains("5 ft") { heightFeet = 5 }
                    else if col0.contains("6'") || col0.contains("6 ft") { heightFeet = 6 }
                    else if col0.contains("8'") || col0.contains("8 ft") { heightFeet = 8 }

                    continue
                }

                // Skip column header rows
                if col0 == "Part #" || col1 == "Part #" { continue }

                // Check for labor rate in the notes column (last non-empty column)
                for c in row.reversed() {
                    let val = c.trimmingCharacters(in: .whitespaces).lowercased()
                    if val.contains("labor") && val.contains("$") {
                        // Extract rate: "Labor: $5.50/ft" → 5.50
                        let nums = val.components(separatedBy: "$")
                        if nums.count > 1 {
                            let rateStr = nums[1].replacingOccurrences(of: "/ft", with: "")
                                .trimmingCharacters(in: .whitespaces)
                            if let rate = Double(rateStr) { laborRate = rate }
                        }
                        break
                    }
                }

                // Parse BOM entry — Part# in col B (index 1)
                let partID: String
                let partNameCol: Int
                if !col1.isEmpty && col1.contains("-") {
                    // Part# in col B
                    partID = col1
                    partNameCol = 2
                } else if !col0.isEmpty && col0.contains("-") {
                    // Part# in col A (alternate format)
                    partID = col0
                    partNameCol = 1
                } else {
                    continue  // not a part row
                }

                guard row.count > partNameCol else { continue }
                let partName = row[partNameCol].trimmingCharacters(in: .whitespaces).lowercased()
                let perPost = row.count > 3 ? Double(row[3].trimmingCharacters(in: .whitespaces)) : nil
                let perSection = row.count > 4 ? Double(row[4].trimmingCharacters(in: .whitespaces)) : nil
                let perFoot = row.count > 5 ? row[5].trimmingCharacters(in: .whitespaces) : ""

                // Classify the part by name
                if partName.contains("post") && !partName.contains("cap") && !partName.contains("gate") {
                    currentPostPartID = partID
                } else if partName.contains("rail") && !partName.contains("tie") {
                    currentRailPartID = partID
                    if let ps = perSection { railsPerSection = Int(ps) }
                } else if partName.contains("panel") {
                    currentPicketPartID = partID
                    picketStyle = .panel
                    if let ps = perSection { picketsPerSection = max(1, Int(ps)) }
                } else if partName.contains("picket") {
                    currentPicketPartID = partID
                    if !perFoot.isEmpty && (perFoot.contains("inch") || perFoot.contains("/")) {
                        picketStyle = .individual
                    } else if let ps = perSection, ps > 0 {
                        picketStyle = .horizontal
                        picketsPerSection = Int(ps)
                    } else {
                        picketStyle = .individual
                    }
                } else if partName.contains("cap") && !partName.contains("loop") {
                    currentPostCapPartID = partID
                } else if partName.contains("bracket") {
                    currentBracketPartID = partID
                } else if partName.contains("walk") && partName.contains("gate") {
                    currentGatePartIDs.walk = partID
                } else if partName.contains("double") && partName.contains("gate") {
                    currentGatePartIDs.dd = partID
                } else if partName.contains("hinge") {
                    currentGatePartIDs.hinge = partID
                } else if partName.contains("latch") {
                    currentGatePartIDs.latch = partID
                } else if partName.contains("concrete") {
                    if let pp = perPost { concretePerPost = pp }
                }
            }

            // Save last type
            if !currentTypeName.isEmpty {
                saveTypeFromBOM(
                    name: currentTypeName, category: category,
                    heightFeet: heightFeet, sectionWidth: sectionWidth,
                    railsPerSection: railsPerSection, picketStyle: picketStyle,
                    picketsPerSection: picketsPerSection, concretePerPost: concretePerPost,
                    postPartID: currentPostPartID, railPartID: currentRailPartID,
                    picketPartID: currentPicketPartID, postCapPartID: currentPostCapPartID,
                    bracketPartID: currentBracketPartID, gatePartIDs: currentGatePartIDs,
                    laborRates: laborRates, explicitLaborRate: laborRate
                )
            }
        }

        refreshPricesFromStore()
    }

    private func saveTypeFromBOM(
        name: String, category: String,
        heightFeet: Int, sectionWidth: Double,
        railsPerSection: Int, picketStyle: CustomFenceType.PicketStyle,
        picketsPerSection: Int, concretePerPost: Double,
        postPartID: String, railPartID: String,
        picketPartID: String, postCapPartID: String,
        bracketPartID: String, gatePartIDs: (walk: String, dd: String, hinge: String, latch: String),
        laborRates: [String: Double], explicitLaborRate: Double = 5.0
    ) {
        // Don't duplicate
        if types.contains(where: { $0.name == name }) { return }

        var ft = CustomFenceType(name: name, category: category)
        ft.heightFeet = heightFeet
        ft.sectionWidth = sectionWidth
        ft.railsPerSection = railsPerSection
        ft.picketStyle = picketStyle
        ft.picketsPerSection = picketsPerSection
        ft.concretePerPost = concretePerPost
        ft.postPartID = postPartID
        ft.railPartID = railPartID
        ft.picketPartID = picketPartID
        ft.postCapPartID = postCapPartID
        ft.bracketPartID = bracketPartID
        ft.walkGatePartID = gatePartIDs.walk
        ft.doubleGatePartID = gatePartIDs.dd
        ft.gateHingePartID = gatePartIDs.hinge
        ft.gateLatchPartID = gatePartIDs.latch

        // Use explicit labor rate from BOM notes first, then fall back to Labor & Rules sheet
        ft.laborRatePerFoot = explicitLaborRate
        if let rate = laborRates[name] {
            ft.laborRatePerFoot = rate
        } else {
            for (key, rate) in laborRates {
                if name.localizedCaseInsensitiveContains(key) || key.localizedCaseInsensitiveContains(name) {
                    ft.laborRatePerFoot = rate
                    break
                }
            }
        }

        // Load prices
        ft.postPrice = priceForPartID(ft.postPartID)
        ft.railPrice = priceForPartID(ft.railPartID)
        ft.picketPrice = priceForPartID(ft.picketPartID)
        ft.postCapPrice = priceForPartID(ft.postCapPartID)
        ft.bracketPrice = priceForPartID(ft.bracketPartID)
        ft.walkGatePrice = priceForPartID(ft.walkGatePartID)
        ft.doubleGatePrice = priceForPartID(ft.doubleGatePartID)
        ft.gateHingePrice = priceForPartID(ft.gateHingePartID)
        ft.gateLatchPrice = priceForPartID(ft.gateLatchPartID)

        types.append(ft)
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(types) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([CustomFenceType].self, from: data) {
            types = decoded
        }
    }
}

// MARK: - Store uploaded custom part prices by part ID

extension PriceImporter {
    static func storeCustomPartPrice(partID: String, price: Double) {
        guard !partID.isEmpty, price > 0 else { return }
        UserDefaults.standard.set(price, forKey: "customPartPrice_\(partID)")
    }
}
