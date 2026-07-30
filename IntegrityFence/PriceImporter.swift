import Foundation
import PDFKit

// MARK: - Import Models

struct ImportedPrice: Identifiable {
    let id = UUID()
    let description: String
    let unitPrice: Double
    let field: ChainLinkField?
    let partID: String?
    let category: String?

    init(description: String, unitPrice: Double, field: ChainLinkField? = nil, partID: String? = nil, category: String? = nil) {
        self.description = description
        self.unitPrice = unitPrice
        self.field = field
        self.partID = partID
        self.category = category
    }
}

enum ChainLinkField: String {
    case meshPerRoll = "Mesh (roll)"
    case topRailPerStick = "Top Rail (21')"
    case terminalPost = "Terminal Post"
    case linePost = "Line Post"
    case tensionBar = "Tension Bar"
    case railEnd = "Rail End"
    case tensionBand = "Tension Band"
    case braceBand = "Brace Band"
    case domeCap = "Dome Cap"
    case loopCap = "Loop Cap"
    case walkGate = "Walk Gate"
    case ddGate = "Double Drive Gate"
    case walkGateHardware = "Walk Gate Hardware"
    case ddGateHardware = "DD Gate Hardware"
    case dropRod = "Drop Rod"
    case walkGateSwingIn = "Walk Gate Swing In"
    case walkGateSwingOut = "Walk Gate Swing Out"
    case ddGateSwingIn = "DD Gate Swing In"
    case ddGateSwingOut = "DD Gate Swing Out"
    case carriageBolt = "Carriage Bolt"
    case tieWire = "Tie Wire"
    case tensionWire = "Tension Wire"
    case hogRings = "Hog Rings"
}

struct ImportResult {
    var detectedHeight: FenceHeight?
    var detectedColor: ChainLinkColor?
    var prices: [ImportedPrice] = []
    var isTemplateImport = false
    var laborRates: [String: Double] = [:]
    var taxRate: Double?
    var removalRate: Double?
    var laborMinimum: Double?

    var matchedCount: Int { prices.filter { $0.field != nil || $0.partID != nil }.count }
}

// MARK: - Price Importer

enum PriceImporter {

    static func parse(url: URL) -> ImportResult {
        guard url.startAccessingSecurityScopedResource() else {
            return ImportResult()
        }
        defer { url.stopAccessingSecurityScopedResource() }

        let ext = url.pathExtension.lowercased()

        // XLSX Template Import
        if ext == "xlsx" || ext == "xls" {
            return parseExcelTemplate(url: url)
        }

        // PDF Invoice Import (legacy)
        guard let doc = PDFDocument(url: url) else { return ImportResult() }
        var fullText = ""
        for i in 0..<doc.pageCount {
            if let page = doc.page(at: i), let text = page.string {
                fullText += text + "\n"
            }
        }
        return parseText(fullText)
    }

    // MARK: - Excel Template Parser

    private static func parseExcelTemplate(url: URL) -> ImportResult {
        guard let sheets = XLSXReader.read(url: url) else { return ImportResult() }

        var result = ImportResult()
        result.isTemplateImport = true

        // Parse Master Parts List tab
        if let masterSheet = sheets.first(where: { $0.name.lowercased().contains("master") }) {
            // Detect layout: original (5-col: Part#, Category, Name, Unit, Price)
            // vs Main (6-col: Part#, Type, Category, Name, Unit, Price)
            let hasTypeColumn: Bool
            if let header = masterSheet.rows.first {
                hasTypeColumn = header.count >= 6 && header[1].lowercased().contains("type")
            } else {
                hasTypeColumn = false
            }

            for row in masterSheet.rows.dropFirst() { // skip header
                let partID: String
                let category: String
                let partName: String
                let priceStr: String

                if hasTypeColumn {
                    // Main format: Part#, Type, Category, Name, Unit, Price
                    guard row.count >= 6 else { continue }
                    partID = row[0].trimmingCharacters(in: .whitespaces)
                    category = row[2].trimmingCharacters(in: .whitespaces)
                    partName = row[3].trimmingCharacters(in: .whitespaces)
                    priceStr = row[5].trimmingCharacters(in: .whitespaces)
                } else {
                    // Original format: Part#, Category, Name, Unit, Price
                    guard row.count >= 5 else { continue }
                    partID = row[0].trimmingCharacters(in: .whitespaces)
                    category = row[1].trimmingCharacters(in: .whitespaces)
                    partName = row[2].trimmingCharacters(in: .whitespaces)
                    priceStr = row[4].trimmingCharacters(in: .whitespaces)
                }

                guard !partID.isEmpty, !partName.isEmpty else { continue }
                guard let price = Double(priceStr), price > 0 else { continue }

                // Normalize Part ID: map WD-xxx/CH-xxx format to P0xx format
                let normalizedID = normalizePartID(partID)

                // Map Part # to wood price field
                let woodField = mapPartToWoodField(normalizedID)
                // Map Part # to chain link field
                let chainField = mapPartToChainLinkField(normalizedID)

                result.prices.append(ImportedPrice(
                    description: partName,
                    unitPrice: price,
                    field: chainField,
                    partID: normalizedID,
                    category: category
                ))

                // If it maps to a wood field, we tag it
                _ = woodField
            }
        }

        // Parse Labor & Rules tab
        if let laborSheet = sheets.first(where: { $0.name.lowercased().contains("labor") }) {
            for row in laborSheet.rows {
                guard row.count >= 3 else { continue }
                let col0 = row[0].trimmingCharacters(in: .whitespaces)
                let col1 = row[1].trimmingCharacters(in: .whitespaces)

                // Labor rates by fence type
                if let rate = Double(col1), rate > 0, rate < 50 {
                    if col0.contains("Privacy") || col0.contains("Shadowbox") ||
                       col0.contains("Horizontal") || col0.contains("Cap") ||
                       col0.contains("Chain Link") {
                        result.laborRates[col0] = rate
                    }
                    if col0.contains("Single Gate") {
                        result.laborRates["singleGateLabor"] = rate
                    }
                    if col0.contains("Double Gate") {
                        result.laborRates["doubleGateLabor"] = rate
                    }
                }

                // Tax rate
                if col0.lowercased().contains("tax rate") {
                    let cleaned = col1.replacingOccurrences(of: "%", with: "")
                    if let tax = Double(cleaned) {
                        result.taxRate = tax
                    }
                }

                // Labor minimum
                if col0.lowercased().contains("labor minimum") {
                    let cleaned = col1.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
                    if let min = Double(cleaned) {
                        result.laborMinimum = min
                    }
                }

                // Removal rate
                if col0.lowercased().contains("removal rate") {
                    let cleaned = col1.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: "/ft", with: "")
                    if let rate = Double(cleaned) {
                        result.removalRate = rate
                    }
                }
            }
        }

        // Store all prices by their original part ID for custom fence type lookups
        for item in result.prices {
            if let partID = item.partID {
                // Store the price keyed by the original part ID (VL-001, CP-003, etc.)
                // so custom fence types can look them up
                UserDefaults.standard.set(item.unitPrice, forKey: "customPartPrice_\(partID)")
            }
        }

        // Also store prices by the original (pre-normalized) part IDs from the sheet
        if let masterSheet = sheets.first(where: { $0.name.lowercased().contains("master") }) {
            let hasTypeColumn: Bool
            if let header = masterSheet.rows.first {
                hasTypeColumn = header.count >= 6 && header[1].lowercased().contains("type")
            } else {
                hasTypeColumn = false
            }
            for row in masterSheet.rows.dropFirst() {
                let partID: String
                let priceStr: String
                if hasTypeColumn {
                    guard row.count >= 6 else { continue }
                    partID = row[0].trimmingCharacters(in: .whitespaces)
                    priceStr = row[5].trimmingCharacters(in: .whitespaces)
                } else {
                    guard row.count >= 5 else { continue }
                    partID = row[0].trimmingCharacters(in: .whitespaces)
                    priceStr = row[4].trimmingCharacters(in: .whitespaces)
                }
                if let price = Double(priceStr), price > 0, !partID.isEmpty {
                    UserDefaults.standard.set(price, forKey: "customPartPrice_\(partID)")
                    let normalized = CustomFenceTypeStore.normalizeCustomPartID(partID)
                    if normalized != partID {
                        UserDefaults.standard.set(price, forKey: "customPartPrice_\(normalized)")
                    }
                }
            }
        }

        // Parse "Custom Types" or "Fence Types" sheet if present
        if let typesSheet = sheets.first(where: {
            let n = $0.name.lowercased()
            return n.contains("custom type") || n.contains("fence type")
        }) {
            CustomFenceTypeStore.shared.importFromExcel(rows: typesSheet.rows)
        }

        // Parse BOM sheets (any sheet with "BOM" in the name, excluding Wood/Chain Link)
        // These create fence types just like Wood BOM and Chain Link BOM work
        CustomFenceTypeStore.shared.importFromBOMSheets(sheets, laborRates: result.laborRates)

        // Refresh all fence type prices from newly imported data
        CustomFenceTypeStore.shared.refreshPricesFromStore()

        return result
    }

    // MARK: - Normalize Part IDs (WD-xxx / CH-xxx → P0xx)

    private static func normalizePartID(_ partID: String) -> String {
        // Already in P0xx format
        if partID.hasPrefix("P0") || partID.hasPrefix("P1") { return partID }

        // Wood parts: WD-001 → P001, etc.
        let woodMap: [String: String] = [
            "WD-001": "P001", "WD-002": "P002", "WD-003": "P003", "WD-004": "P004",
            "WD-005": "P005", "WD-006": "P006", "WD-007": "P007", "WD-008": "P008",
            "WD-009": "P009", "WD-010": "P010", "WD-011": "P011", "WD-012": "P012",
            "WD-013": "P013", "WD-014": "P014", "WD-015": "P015", "WD-016": "P016",
            "WD-017": "P017", "WD-018": "P018", "WD-019": "P019", "WD-020": "P020",
            "WD-021": "P021",
        ]
        if let mapped = woodMap[partID] { return mapped }

        // Chain link parts: CH-001 → P022, etc.
        let chainMap: [String: String] = [
            "CH-001": "P022",  // Terminal Post Cap
            "CH-002": "P023",  // Brace Band
            "CH-003": "P024",  // Rail End
            "CH-004": "P025",  // Tension Band
            "CH-005": "P026",  // Loop Cap
            "CH-006": "P027",  // Top Rail Tie
            "CH-007": "P028",  // Line Post Tie
            "CH-008": "P029",  // Tension Bar
            "CH-009": "P030",  // Top Rail (21' stick)
            "CH-010": "P031",  // Chain Link Mesh
            "CH-011": "P032",  // CL Terminal Post
            "CH-012": "P033",  // CL Line Post
            "CH-013": "PCL034",  // CL Walk Gate — chain link only, NOT wood swing
            "CH-014": "PCL035",  // CL DD Gate — chain link only, NOT wood swing
            "CH-015": "PCL036",  // Walk Gate Hardware Set — chain link only
            "CH-016": "PCL037",  // DD Gate Hardware Set — chain link only
            "CH-017": "P038",    // Tension Wire
            "CH-018": "P039",    // Carriage Bolt
            "CH-019": "P040",    // Hog Rings
            "CH-020": "P018",    // Concrete (same as wood)
        ]
        if let mapped = chainMap[partID] { return mapped }

        return partID
    }

    // MARK: - Part # → Wood Price Mapping

    private static func mapPartToWoodField(_ partID: String) -> String? {
        switch partID {
        case "P001": return "post4x4x8"
        case "P002": return "post5x5x8"
        case "P003": return "post4x4x12"
        case "P004": return "post6x6x12"
        case "P005": return "pinePicket6"
        case "P006": return "cedarPicket6"
        case "P007": return "pinePicket8"
        case "P008": return "cedarPicket8"
        case "P009": return "pineRail"
        case "P010": return "cedarRail8"
        case "P011": return "cedarRail10"
        case "P012": return "cedarCap2x6x16"
        case "P013": return "cedarTrim1x4"
        case "P014": return "deckScrewsPerLb"
        case "P015": return "nail175"
        case "P016": return "nail3"
        case "P017": return "lagScrew"
        case "P018": return "concrete80lb"
        case "P019": return "hingeSet"
        case "P020": return "latch"
        case "P021": return "dropRod"
        case "P034": return "singleGateSwingIn"
        case "P035": return "singleGateSwingOut"
        case "P036": return "doubleGateSwingIn"
        case "P037": return "doubleGateSwingOut"
        default: return nil
        }
    }

    // MARK: - Part # → Chain Link Mapping

    private static func mapPartToChainLinkField(_ partID: String) -> ChainLinkField? {
        switch partID {
        case "P022": return .domeCap        // Terminal Post Cap
        case "P023": return .braceBand
        case "P024": return .railEnd
        case "P025": return .tensionBand
        case "P026": return .loopCap
        case "P027": return nil              // Top Rail Tie (not in ChainLinkPriceSet — consumable)
        case "P028": return nil              // Line Post Tie (consumable)
        case "P029": return .tensionBar
        case "P030": return .topRailPerStick
        case "P031": return .meshPerRoll
        case "P032": return .terminalPost
        case "P033": return .linePost
        case "PCL034": return .walkGate       // CL Walk Gate
        case "PCL035": return .ddGate         // CL DD Gate
        case "PCL036": return .walkGateHardware // Walk Gate Hardware Set
        case "PCL037": return .ddGateHardware // DD Gate Hardware Set
        case "P038": return .tensionWire      // Tension Wire
        case "P039": return .carriageBolt     // Carriage Bolt
        case "P040": return .hogRings         // Hog Rings
        case "P041": return .walkGateSwingIn
        case "P042": return .walkGateSwingOut
        case "P043": return .ddGateSwingIn
        case "P044": return .ddGateSwingOut
        default: return nil
        }
    }

    // MARK: - Apply Template Import

    static func applyTemplate(_ result: ImportResult, to store: PriceStore) {
        var wood = store.wood

        for item in result.prices {
            guard let partID = item.partID else { continue }

            // Update wood prices by Part #
            if let woodField = mapPartToWoodField(partID) {
                switch woodField {
                case "post4x4x8": wood.post4x4x8 = item.unitPrice
                case "post5x5x8": wood.post5x5x8 = item.unitPrice
                case "post4x4x12": wood.post4x4x12 = item.unitPrice
                case "post6x6x12": wood.post6x6x12 = item.unitPrice
                case "pinePicket6": wood.pinePicket6 = item.unitPrice
                case "cedarPicket6": wood.cedarPicket6 = item.unitPrice
                case "pinePicket8": wood.pinePicket8 = item.unitPrice
                case "cedarPicket8": wood.cedarPicket8 = item.unitPrice
                case "pineRail": wood.pineRail = item.unitPrice
                case "cedarRail8": wood.cedarRail8 = item.unitPrice
                case "cedarRail10": wood.cedarRail10 = item.unitPrice
                case "cedarCap2x6x16": wood.cedarCap2x6x16 = item.unitPrice
                case "cedarTrim1x4": wood.cedarTrim1x4 = item.unitPrice
                case "deckScrewsPerLb": wood.deckScrewsPerLb = item.unitPrice
                case "nail175": wood.nail175 = item.unitPrice
                case "nail3": wood.nail3 = item.unitPrice
                case "lagScrew": wood.lagScrew = item.unitPrice
                case "concrete80lb": wood.concrete80lb = item.unitPrice
                case "hingeSet": wood.hingeSet = item.unitPrice
                case "latch": wood.latch = item.unitPrice
                case "dropRod": wood.dropRod = item.unitPrice
                case "singleGateSwingIn": wood.singleGateSwingIn = item.unitPrice
                case "singleGateSwingOut": wood.singleGateSwingOut = item.unitPrice
                case "doubleGateSwingIn": wood.doubleGateSwingIn = item.unitPrice
                case "doubleGateSwingOut": wood.doubleGateSwingOut = item.unitPrice
                default: break
                }
            }

            // Update chain link prices by Part #
            if let chainField = mapPartToChainLinkField(partID) {
                for height in FenceHeight.allCases {
                    for color in ChainLinkColor.allCases {
                        var prices = store.chainLinkPrices(height: height, color: color)
                        switch chainField {
                        case .meshPerRoll: prices.meshPerRoll = item.unitPrice
                        case .topRailPerStick: prices.topRailPerStick = item.unitPrice
                        case .terminalPost: prices.terminalPost = item.unitPrice
                        case .linePost: prices.linePost = item.unitPrice
                        case .tensionBar: prices.tensionBar = item.unitPrice
                        case .railEnd: prices.railEnd = item.unitPrice
                        case .tensionBand: prices.tensionBand = item.unitPrice
                        case .braceBand: prices.braceBand = item.unitPrice
                        case .domeCap: prices.domeCap = item.unitPrice
                        case .loopCap: prices.loopCap = item.unitPrice
                        case .walkGate: prices.walkGate = item.unitPrice
                        case .ddGate: prices.ddGate = item.unitPrice
                        case .walkGateHardware: prices.walkGateHardware = item.unitPrice
                        case .ddGateHardware: prices.ddGateHardware = item.unitPrice
                        case .dropRod: prices.dropRod = item.unitPrice
                        case .walkGateSwingIn: prices.walkGateSwingIn = item.unitPrice
                        case .walkGateSwingOut: prices.walkGateSwingOut = item.unitPrice
                        case .ddGateSwingIn: prices.ddGateSwingIn = item.unitPrice
                        case .ddGateSwingOut: prices.ddGateSwingOut = item.unitPrice
                        case .carriageBolt: prices.carriageBolt = item.unitPrice
                        case .tieWire: prices.tieWire = item.unitPrice
                        case .tensionWire: prices.tensionWire = item.unitPrice
                        case .hogRings: prices.hogRings = item.unitPrice
                        }
                        store.setChainLinkPrices(prices, height: height, color: color)
                    }
                }
            }
        }

        // Apply labor minimum from template
        if let laborMin = result.laborMinimum {
            wood.laborMinimum = laborMin
        }

        store.wood = wood
        store.saveWood()

        // Apply labor rates and settings
        if let tax = result.taxRate {
            AppSettings.shared.taxRate = tax
            AppSettings.shared.save()
        }
        if let removal = result.removalRate {
            AppSettings.shared.removalRatePerFoot = removal
            AppSettings.shared.save()
        }

        // Update custom parts by matching name
        let customStore = CustomPartStore.shared
        for item in result.prices {
            let name = item.description.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            // Try matching in both wood and chainLink custom parts
            customStore.updateByName(name: name, fenceType: "wood", newPrice: item.unitPrice)
            customStore.updateByName(name: name, fenceType: "chainLink", newPrice: item.unitPrice)
        }
    }

    // MARK: - Legacy PDF Import

    static func parseText(_ text: String) -> ImportResult {
        var result = ImportResult()

        let upper = text.uppercased()
        if upper.contains("BLACK") || upper.contains("BLK") {
            result.detectedColor = .black
        } else if upper.contains("GAW") || upper.contains("GALV") {
            result.detectedColor = .galvanized
        }

        if upper.contains("X 48 X") || upper.contains("4'H") || upper.contains("X 4'") {
            result.detectedHeight = .four
        } else if upper.contains("X 60 X") || upper.contains("5'H") || upper.contains("X 5'") {
            result.detectedHeight = .five
        } else if upper.contains("X 72 X") || upper.contains("6'H") || upper.contains("X 6'") {
            result.detectedHeight = .six
        }

        let lines = text.components(separatedBy: .newlines)
        for line in lines {
            guard let parsed = parseLine(line) else { continue }
            let field = matchField(parsed.description)
            result.prices.append(ImportedPrice(
                description: parsed.description,
                unitPrice: parsed.unitPrice,
                field: field
            ))
        }

        return result
    }

    private struct ParsedLine {
        let description: String
        let unitPrice: Double
    }

    private static func parseLine(_ line: String) -> ParsedLine? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        let tokens = trimmed.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        guard tokens.count >= 5 else { return nil }
        guard let _ = Int(tokens[0]) else { return nil }

        guard let extPrice = Double(tokens.last ?? ""),
              tokens.count >= 2,
              let unitPrice = Double(tokens[tokens.count - 2]) else {
            return nil
        }

        let units = ["EA", "ROLL", "BG", "BAG"]
        var uomIndex: Int?
        for i in stride(from: tokens.count - 3, through: 2, by: -1) {
            if units.contains(tokens[i].uppercased()) {
                uomIndex = i
                break
            }
        }
        guard let ui = uomIndex, ui >= 3 else { return nil }

        var qtyIndex: Int?
        for i in stride(from: ui - 1, through: 2, by: -1) {
            if Double(tokens[i]) != nil {
                qtyIndex = i
                break
            }
        }
        guard let qi = qtyIndex, qi >= 2 else { return nil }

        let descTokens = tokens[1..<qi]
        let desc = descTokens.joined(separator: " ")
        guard !desc.isEmpty else { return nil }
        _ = extPrice
        return ParsedLine(description: desc, unitPrice: unitPrice)
    }

    private static func matchField(_ desc: String) -> ChainLinkField? {
        let d = desc.uppercased()

        if d.contains("KK") && (d.contains("EXT") || d.contains("GAW") || d.contains("KNK")) { return .meshPerRoll }
        if d.contains("SWEDGE") || (d.contains("1 3/8") && d.contains("21")) { return .topRailPerStick }
        if d.contains("2 3/8") && !d.contains("DOME") && !d.contains("GATE") && !d.contains("DRIVE") && !d.contains("WALK") {
            if d.contains("6'") || d.contains("7'") || d.contains("8'") || d.contains("9'") || d.contains("10'") { return .terminalPost }
        }
        if d.contains("1 5/8") && !d.contains("LOOP") && !d.contains("ALUM") {
            if d.contains("6'") || d.contains("7'") || d.contains("8'") || d.contains("9'") || d.contains("10'") { return .linePost }
        }
        if d.contains("TENSION BAR") { return .tensionBar }
        if d.contains("TENSION BAND") { return .tensionBand }
        if d.contains("BRACE BAND") { return .braceBand }
        if d.contains("RAIL END") { return .railEnd }
        if d.contains("DOME") && d.contains("CAP") { return .domeCap }
        if d.contains("LOOP") && d.contains("CAP") { return .loopCap }
        if d.contains("SGL") && d.contains("WALK") && d.contains("GATE") { return .walkGate }
        if d.contains("DD") && d.contains("GATE") && d.contains("RESI") { return .ddGate }
        if d.contains("WALK") && d.contains("GATE") && d.contains("SET") { return .walkGateHardware }
        if (d.contains("DRIVE") || d.contains("DGS")) && d.contains("GATE") && d.contains("SET") { return .ddGateHardware }
        if d.contains("DOUBLE") && d.contains("DRIVE") && d.contains("HARDWARE") { return .ddGateHardware }
        if d.contains("DROP") && d.contains("ROD") { return .dropRod }
        if d.contains("CARRIAGE") && d.contains("BOLT") { return .carriageBolt }
        if d.contains("TIE") && (d.contains("VYL") || d.contains("ALUM TIE") || d.contains("#33")) { return .tieWire }
        if d.contains("TENSION") && d.contains("WIRE") { return .tensionWire }
        if d.contains("HOG") && d.contains("RING") { return .hogRings }
        return nil
    }

    // MARK: - Legacy PDF Apply

    static func apply(_ result: ImportResult, to store: PriceStore) {
        guard let height = result.detectedHeight,
              let color = result.detectedColor else { return }

        var prices = store.chainLinkPrices(height: height, color: color)

        for item in result.prices {
            guard let field = item.field else { continue }
            switch field {
            case .meshPerRoll: prices.meshPerRoll = item.unitPrice
            case .topRailPerStick: prices.topRailPerStick = item.unitPrice
            case .terminalPost: prices.terminalPost = item.unitPrice
            case .linePost: prices.linePost = item.unitPrice
            case .tensionBar: prices.tensionBar = item.unitPrice
            case .railEnd: prices.railEnd = item.unitPrice
            case .tensionBand: prices.tensionBand = item.unitPrice
            case .braceBand: prices.braceBand = item.unitPrice
            case .domeCap: prices.domeCap = item.unitPrice
            case .loopCap: prices.loopCap = item.unitPrice
            case .walkGate: prices.walkGate = item.unitPrice
            case .ddGate: prices.ddGate = item.unitPrice
            case .walkGateHardware: prices.walkGateHardware = item.unitPrice
            case .ddGateHardware: prices.ddGateHardware = item.unitPrice
            case .dropRod: prices.dropRod = item.unitPrice
            case .walkGateSwingIn: prices.walkGateSwingIn = item.unitPrice
            case .walkGateSwingOut: prices.walkGateSwingOut = item.unitPrice
            case .ddGateSwingIn: prices.ddGateSwingIn = item.unitPrice
            case .ddGateSwingOut: prices.ddGateSwingOut = item.unitPrice
            case .carriageBolt: prices.carriageBolt = item.unitPrice
            case .tieWire: prices.tieWire = item.unitPrice
            case .tensionWire: prices.tensionWire = item.unitPrice
            case .hogRings: prices.hogRings = item.unitPrice
            }
        }

        store.setChainLinkPrices(prices, height: height, color: color)
    }
}

// MARK: - XLSX Reader (native ZIP + XML parsing, iOS-compatible)

import Compression

struct XLSXSheet {
    let name: String
    var rows: [[String]]
}

enum XLSXReader {

    static func read(url: URL) -> [XLSXSheet]? {
        guard let zipData = try? Data(contentsOf: url) else { return nil }
        let entries = readZIPEntries(zipData)

        // Read shared strings
        let sharedStrings: [String]
        if let ssData = entries["xl/sharedStrings.xml"] {
            sharedStrings = parseSharedStrings(data: ssData)
        } else {
            sharedStrings = []
        }

        // Read workbook.xml to get sheet names
        let sheetNames: [String]
        if let wbData = entries["xl/workbook.xml"] {
            sheetNames = parseWorkbook(data: wbData)
        } else {
            return nil
        }

        // Read each sheet
        var sheets: [XLSXSheet] = []
        for (index, name) in sheetNames.enumerated() {
            let key = "xl/worksheets/sheet\(index + 1).xml"
            if let sheetData = entries[key],
               let rows = parseSheet(data: sheetData, sharedStrings: sharedStrings) {
                sheets.append(XLSXSheet(name: name, rows: rows))
            }
        }

        return sheets.isEmpty ? nil : sheets
    }

    // MARK: - Minimal ZIP Reader

    private static func readZIPEntries(_ data: Data) -> [String: Data] {
        let bytes = [UInt8](data)
        let count = bytes.count

        // Step 1: Parse the Central Directory (at the end of the ZIP) to get
        // accurate file sizes. This handles data descriptors (bit 3 flag)
        // where local file headers have size=0.
        struct CDEntry {
            let fileName: String
            let compressionMethod: UInt16
            let compressedSize: Int
            let uncompressedSize: Int
            let localHeaderOffset: Int
        }

        // Find End of Central Directory record (scan from end)
        var eocdOffset = -1
        for i in stride(from: count - 22, through: max(0, count - 65557), by: -1) {
            if bytes[i] == 0x50, bytes[i+1] == 0x4b, bytes[i+2] == 0x05, bytes[i+3] == 0x06 {
                eocdOffset = i
                break
            }
        }

        var cdEntries: [CDEntry] = []

        if eocdOffset >= 0 {
            let cdOffset = Int(UInt32(bytes[eocdOffset+16]) | (UInt32(bytes[eocdOffset+17]) << 8) |
                                (UInt32(bytes[eocdOffset+18]) << 16) | (UInt32(bytes[eocdOffset+19]) << 24))
            let cdCount = Int(UInt16(bytes[eocdOffset+10]) | (UInt16(bytes[eocdOffset+11]) << 8))

            var pos = cdOffset
            for _ in 0..<cdCount {
                guard pos + 46 <= count else { break }
                guard bytes[pos] == 0x50, bytes[pos+1] == 0x4b,
                      bytes[pos+2] == 0x01, bytes[pos+3] == 0x02 else { break }

                let method = UInt16(bytes[pos+10]) | (UInt16(bytes[pos+11]) << 8)
                let compSize = Int(UInt32(bytes[pos+20]) | (UInt32(bytes[pos+21]) << 8) |
                                    (UInt32(bytes[pos+22]) << 16) | (UInt32(bytes[pos+23]) << 24))
                let uncompSize = Int(UInt32(bytes[pos+24]) | (UInt32(bytes[pos+25]) << 8) |
                                      (UInt32(bytes[pos+26]) << 16) | (UInt32(bytes[pos+27]) << 24))
                let nameLen = Int(UInt16(bytes[pos+28]) | (UInt16(bytes[pos+29]) << 8))
                let extraLen = Int(UInt16(bytes[pos+30]) | (UInt16(bytes[pos+31]) << 8))
                let commentLen = Int(UInt16(bytes[pos+32]) | (UInt16(bytes[pos+33]) << 8))
                let localOffset = Int(UInt32(bytes[pos+42]) | (UInt32(bytes[pos+43]) << 8) |
                                       (UInt32(bytes[pos+44]) << 16) | (UInt32(bytes[pos+45]) << 24))

                let nameStart = pos + 46
                guard nameStart + nameLen <= count else { break }
                let name = String(data: Data(bytes[nameStart..<(nameStart + nameLen)]), encoding: .utf8) ?? ""

                cdEntries.append(CDEntry(fileName: name, compressionMethod: method,
                                         compressedSize: compSize, uncompressedSize: uncompSize,
                                         localHeaderOffset: localOffset))

                pos = nameStart + nameLen + extraLen + commentLen
            }
        }

        // Step 2: Read file data using central directory info
        var entries: [String: Data] = [:]

        for cd in cdEntries {
            guard !cd.fileName.hasSuffix("/"), cd.compressedSize > 0 else { continue }

            let lh = cd.localHeaderOffset
            guard lh + 30 <= count else { continue }

            let nameLen = Int(UInt16(bytes[lh+26]) | (UInt16(bytes[lh+27]) << 8))
            let extraLen = Int(UInt16(bytes[lh+28]) | (UInt16(bytes[lh+29]) << 8))
            let dataStart = lh + 30 + nameLen + extraLen

            guard dataStart + cd.compressedSize <= count else { continue }
            let compressedData = Data(bytes[dataStart..<(dataStart + cd.compressedSize)])

            if cd.compressionMethod == 0 {
                entries[cd.fileName] = compressedData
            } else if cd.compressionMethod == 8 {
                if let decompressed = decompressDeflate(compressedData, expectedSize: cd.uncompressedSize) {
                    entries[cd.fileName] = decompressed
                }
            }
        }

        // Fallback: if central directory parsing failed, try local headers (old method)
        if entries.isEmpty {
            var offset = 0
            while offset + 30 <= count {
                guard bytes[offset] == 0x50, bytes[offset+1] == 0x4b,
                      bytes[offset+2] == 0x03, bytes[offset+3] == 0x04 else { break }

                let compressionMethod = UInt16(bytes[offset+8]) | (UInt16(bytes[offset+9]) << 8)
                let compressedSize = Int(UInt32(bytes[offset+18]) | (UInt32(bytes[offset+19]) << 8) |
                                         (UInt32(bytes[offset+20]) << 16) | (UInt32(bytes[offset+21]) << 24))
                let uncompressedSize = Int(UInt32(bytes[offset+22]) | (UInt32(bytes[offset+23]) << 8) |
                                           (UInt32(bytes[offset+24]) << 16) | (UInt32(bytes[offset+25]) << 24))
                let nameLen = Int(UInt16(bytes[offset+26]) | (UInt16(bytes[offset+27]) << 8))
                let extraLen = Int(UInt16(bytes[offset+28]) | (UInt16(bytes[offset+29]) << 8))

                let nameStart = offset + 30
                guard nameStart + nameLen <= count else { break }
                let nameData = Data(bytes[nameStart..<(nameStart + nameLen)])
                let fileName = String(data: nameData, encoding: .utf8) ?? ""

                let dataStart = nameStart + nameLen + extraLen
                guard dataStart + compressedSize <= count else { break }

                if compressedSize > 0 && !fileName.hasSuffix("/") {
                    let compressedData = Data(bytes[dataStart..<(dataStart + compressedSize)])
                    if compressionMethod == 0 {
                        entries[fileName] = compressedData
                    } else if compressionMethod == 8 {
                        if let decompressed = decompressDeflate(compressedData, expectedSize: uncompressedSize) {
                            entries[fileName] = decompressed
                        }
                    }
                }
                offset = dataStart + compressedSize
            }
        }

        return entries
    }

    private static func decompressDeflate(_ data: Data, expectedSize: Int) -> Data? {
        let bufferSize = max(expectedSize, 65536)
        let destinationBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { destinationBuffer.deallocate() }

        let decodedSize = data.withUnsafeBytes { sourcePtr -> Int in
            guard let baseAddress = sourcePtr.baseAddress else { return 0 }
            return compression_decode_buffer(
                destinationBuffer, bufferSize,
                baseAddress.assumingMemoryBound(to: UInt8.self), data.count,
                nil, COMPRESSION_ZLIB
            )
        }

        guard decodedSize > 0 else { return nil }
        return Data(bytes: destinationBuffer, count: decodedSize)
    }

    // MARK: - XML Parsers

    private static func parseSharedStrings(data: Data) -> [String] {
        let parser = SharedStringsParser()
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = parser
        xmlParser.parse()
        return parser.strings
    }

    private static func parseWorkbook(data: Data) -> [String] {
        let parser = WorkbookParser()
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = parser
        xmlParser.parse()
        return parser.sheetNames
    }

    private static func parseSheet(data: Data, sharedStrings: [String]) -> [[String]]? {
        let parser = SheetParser(sharedStrings: sharedStrings)
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = parser
        xmlParser.parse()
        return parser.rows.isEmpty ? nil : parser.rows
    }
}

// MARK: - XML Parsers for XLSX

private class SharedStringsParser: NSObject, XMLParserDelegate {
    var strings: [String] = []
    private var currentText = ""
    private var inSI = false
    private var fullString = ""

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        if name == "si" {
            inSI = true
            fullString = ""
        }
        if name == "t" { currentText = "" }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "t" && inSI {
            fullString += currentText
        }
        if name == "si" {
            strings.append(fullString)
            inSI = false
        }
    }
}

private class WorkbookParser: NSObject, XMLParserDelegate {
    var sheetNames: [String] = []

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        if name == "sheet", let sheetName = attributes["name"] {
            sheetNames.append(sheetName)
        }
    }
}

private class SheetParser: NSObject, XMLParserDelegate {
    let sharedStrings: [String]
    var rows: [[String]] = []
    private var currentRow: [String] = []
    private var currentCellRef = ""
    private var currentCellType = ""
    private var currentValue = ""
    private var inlineString = ""
    private var inCell = false
    private var inValue = false
    private var inInlineStr = false
    private var inT = false
    private var maxCol = 0

    init(sharedStrings: [String]) {
        self.sharedStrings = sharedStrings
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        if name == "row" {
            currentRow = []
        } else if name == "c" {
            currentCellRef = attributes["r"] ?? ""
            currentCellType = attributes["t"] ?? ""
            currentValue = ""
            inlineString = ""
            inCell = true
        } else if name == "v" && inCell {
            inValue = true
            currentValue = ""
        } else if name == "is" && inCell {
            inInlineStr = true
            inlineString = ""
        } else if name == "t" && (inInlineStr || inCell) {
            inT = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inValue {
            currentValue += string
        } else if inT && inInlineStr {
            inlineString += string
        } else if inT && inCell {
            // <t> directly inside <c> for some formats
            inlineString += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "t" {
            inT = false
        } else if name == "v" {
            inValue = false
        } else if name == "is" {
            inInlineStr = false
        } else if name == "c" {
            let colIndex = columnIndex(from: currentCellRef)
            while currentRow.count <= colIndex {
                currentRow.append("")
            }
            if currentCellType == "s" {
                // Shared string reference
                if let idx = Int(currentValue), idx < sharedStrings.count {
                    currentRow[colIndex] = sharedStrings[idx]
                }
            } else if currentCellType == "inlineStr" {
                // Inline string: <is><t>text</t></is>
                currentRow[colIndex] = inlineString
            } else {
                // Numeric or other: use <v> value
                currentRow[colIndex] = currentValue
            }
            maxCol = max(maxCol, colIndex)
            inCell = false
            inInlineStr = false
            inT = false
        } else if name == "row" {
            if !currentRow.isEmpty {
                rows.append(currentRow)
            }
        }
    }

    private func columnIndex(from ref: String) -> Int {
        var col = 0
        for ch in ref {
            if ch.isLetter {
                col = col * 26 + Int(ch.asciiValue! - 64)
            } else {
                break
            }
        }
        return col - 1
    }
}
