import Foundation
import Vision
import UIKit

enum BidPhotoScanner {

    struct ScanResult {
        var rawText: String = ""
        var items: [ScannedItem] = []
        var subtotal: Double = 0
        var tax: Double = 0
        var total: Double = 0
        var customerName: String = ""
        var vendor: String = ""
    }

    struct ScannedItem: Identifiable {
        let id = UUID()
        var name: String
        var quantity: Double
        var unitPrice: Double
        var extendedPrice: Double
    }

    /// Run OCR on an image and parse the text into bid line items
    static func scan(image: UIImage, completion: @escaping (ScanResult) -> Void) {
        guard let cgImage = image.cgImage else {
            completion(ScanResult())
            return
        }

        let request = VNRecognizeTextRequest { request, error in
            guard let observations = request.results as? [VNRecognizedTextObservation] else {
                DispatchQueue.main.async { completion(ScanResult()) }
                return
            }

            var allLines: [String] = []
            for obs in observations {
                if let candidate = obs.topCandidates(1).first {
                    allLines.append(candidate.string)
                }
            }

            let rawText = allLines.joined(separator: "\n")
            let result = parseOCRText(allLines, rawText: rawText)
            DispatchQueue.main.async { completion(result) }
        }

        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        DispatchQueue.global(qos: .userInitiated).async {
            try? handler.perform([request])
        }
    }

    // MARK: - Parsing

    private static func parseOCRText(_ lines: [String], rawText: String) -> ScanResult {
        var result = ScanResult()
        result.rawText = rawText

        // Try to find vendor/company name (usually first few non-empty lines)
        for line in lines.prefix(8) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let upper = trimmed.uppercased()
            if trimmed.count > 3 && !trimmed.contains("$") && !isDateLine(trimmed)
                && !upper.contains("INVOICE") && !upper.contains("ESTIMATE")
                && !upper.contains("QUOTE") && !upper.contains("CONTRACT")
                && !upper.contains("CUSTOMER") && !upper.contains("ADDRESS")
                && !upper.contains("PHONE") && !upper.contains("EMAIL")
                && !upper.contains("LLC") && !upper.contains("CITY") {
                result.vendor = trimmed
                break
            }
        }

        // Extract customer name
        result.customerName = extractCustomer(from: lines)

        // Try priced line items first (invoice/receipt style)
        result.items = extractLineItems(from: lines)

        // Extract totals from labeled lines
        result.subtotal = extractDollarValue(from: lines, labels: ["subtotal", "sub total", "sub-total", "sales total"])
        result.tax = extractDollarValue(from: lines, labels: ["tax", "sales tax"])
        result.total = extractDollarValue(from: lines, labels: ["total", "grand total", "total due", "amount due", "balance due", "total (usd)"])

        // If no items found via priced parsing, try contract/spec-style parsing
        if result.items.isEmpty {
            result.items = extractSpecItems(from: lines, vendor: result.vendor)
        }

        // If still no labeled total, find any standalone dollar amounts
        if result.total == 0 {
            result.total = extractLargestDollarAmount(from: lines)
        }

        // If we got a total but no subtotal, derive it
        if result.subtotal == 0 && result.total > 0 && result.tax > 0 {
            result.subtotal = result.total - result.tax
        }

        // If no total found, sum up items (only if items have prices)
        if result.total == 0 && !result.items.isEmpty {
            let itemTotal = result.items.reduce(0) { $0 + $1.extendedPrice }
            if itemTotal > 0 { result.total = itemTotal }
        }

        return result
    }

    // MARK: - Customer Extraction

    private static func extractCustomer(from lines: [String]) -> String {
        for (i, line) in lines.enumerated() {
            let upper = line.uppercased()

            // "Customer Name: John Smith" on the same line
            if upper.contains("CUSTOMER NAME") || upper.contains("CUSTOMER:") {
                // Check if name is on the same line after the label
                let separators = ["Customer Name:", "Customer name:", "customer name:",
                                  "CUSTOMER NAME:", "Customer:", "CUSTOMER:"]
                for sep in separators {
                    if let range = line.range(of: sep, options: .caseInsensitive) {
                        let after = String(line[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                        if after.count > 2 { return after }
                    }
                }
                // Fall through to check next lines
            }

            if upper.contains("BILL TO") || upper.contains("CUSTOMER") || upper.contains("SOLD TO") {
                // Look at next non-empty line
                for j in (i+1)..<min(i+4, lines.count) {
                    let candidate = lines[j].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !candidate.isEmpty && candidate.count > 2 && !candidate.contains("$")
                        && !candidate.uppercased().contains("SHIP") && !candidate.uppercased().contains("ADDRESS")
                        && !candidate.uppercased().contains("PHONE") && !candidate.uppercased().contains("EMAIL")
                        && !candidate.uppercased().contains("CITY") && !candidate.uppercased().contains("DATE") {
                        return candidate
                    }
                }
            }
        }
        return ""
    }

    // MARK: - Priced Line Items (Invoice/Receipt style)

    private static func extractLineItems(from lines: [String]) -> [ScannedItem] {
        var items: [ScannedItem] = []

        let dollarPattern = #"\$[\d,]+\.?\d{0,2}"#
        let dollarRegex = try! NSRegularExpression(pattern: dollarPattern)

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let upper = trimmed.uppercased()

            // Skip header/footer/total lines
            if upper.contains("SUBTOTAL") || upper.contains("SUB TOTAL") || upper == "TOTAL"
                || upper.contains("GRAND TOTAL") || upper.contains("BALANCE") || upper.contains("AMOUNT DUE")
                || upper.contains("SALES TAX") || upper.contains("TAX TOTAL")
                || upper.contains("BILL TO") || upper.contains("SHIP TO")
                || upper.contains("INVOICE") || upper.contains("ESTIMATE")
                || upper.contains("QUOTE") || upper.contains("PAYMENT")
                || upper.contains("TERMS") || upper.contains("DEPOSIT")
                || upper.contains("CONTRACT") || upper.contains("CUSTOMER")
                || upper.contains("SPECIFICATIONS") || upper.contains("DIAGRAM") {
                continue
            }

            // Find all dollar amounts in the line
            let range = NSRange(trimmed.startIndex..., in: trimmed)
            let matches = dollarRegex.matches(in: trimmed, range: range)

            guard !matches.isEmpty else { continue }

            // Extract dollar values
            var dollarValues: [Double] = []
            for match in matches {
                if let r = Range(match.range, in: trimmed) {
                    let raw = String(trimmed[r]).replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
                    if let val = Double(raw) {
                        dollarValues.append(val)
                    }
                }
            }

            guard !dollarValues.isEmpty else { continue }

            // Extract the description part (before the first dollar sign)
            let descPart: String
            if let dollarIdx = trimmed.firstIndex(of: "$") {
                descPart = String(trimmed[trimmed.startIndex..<dollarIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                descPart = trimmed
            }

            let cleanDesc = descPart.trimmingCharacters(in: .whitespaces)
            if cleanDesc.count < 2 { continue }

            let qty = extractQuantity(from: descPart)
            let name = cleanItemName(descPart)

            if name.isEmpty { continue }

            let extendedPrice: Double
            let unitPrice: Double

            if dollarValues.count >= 2 {
                unitPrice = dollarValues[0]
                extendedPrice = dollarValues[1]
            } else {
                extendedPrice = dollarValues[0]
                unitPrice = qty > 0 ? extendedPrice / qty : extendedPrice
            }

            items.append(ScannedItem(
                name: name,
                quantity: qty > 0 ? qty : 1,
                unitPrice: unitPrice,
                extendedPrice: extendedPrice
            ))
        }

        return items
    }

    // MARK: - Spec/Contract Line Items (no per-item pricing)

    private static func extractSpecItems(from lines: [String], vendor: String = "") -> [ScannedItem] {
        var items: [ScannedItem] = []
        var inSpecSection = false

        // Fence material keywords that indicate a spec line — must describe a *material*
        let fenceKeywords = [
            "cedar", "privacy", "picket", "gate", "post", "rail",
            "chain link", "chainlink", "vinyl", "panel", "board",
            "concrete", "gravel", "cap", "hinge", "latch", "bracket",
            "4x4", "5x5", "6x6", "2x4", "2x6", "4x4x8", "line post",
            "gate post", "corner post", "end post", "terminal", "top rail",
            "double gate", "single gate", "walk gate", "drive gate",
            "treated", "pressure", "stain", "galvanized", "mesh", "fabric"
        ]

        // Skip keywords — lines we never want as spec items
        let skipKeywords = [
            "contract", "customer", "address", "city", "state", "zip",
            "phone", "email", "diagram", "signature", "terms",
            "conditions", "invoice", "estimate", "quote", "payment",
            "homeowner", "responsible", "built on", "fence & outdoor",
            "driven by", "proven in", "sales rep", "deposit",
            "utility", "surveyor", "delinquent", "cash", "check", "card",
            "fence co", "fencing co", "outdoor co", "llc", "inc.",
            "quality", "service", "@", "gmail", ".com", "www."
        ]

        // Build vendor skip words from detected vendor name
        var vendorWords: [String] = []
        if !vendor.isEmpty {
            vendorWords = vendor.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count > 2 }
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count > 3 else { continue }

            let lower = trimmed.lowercased()

            // Detect start of specifications section
            if lower.contains("specification") {
                inSpecSection = true
                continue
            }

            // Stop at diagram/terms sections
            if lower.contains("diagram") || lower.contains("terms & conditions")
                || lower.contains("terms and conditions") || lower.contains("customer's signature") {
                inSpecSection = false
                continue
            }

            // Skip non-spec lines
            if skipKeywords.contains(where: { lower.contains($0) }) { continue }

            // Skip if line closely matches the vendor/company name
            if !vendorWords.isEmpty {
                let matchCount = vendorWords.filter { lower.contains($0) }.count
                if matchCount >= 2 || (vendorWords.count == 1 && matchCount == 1) {
                    continue
                }
            }

            // Skip lines that look like a company name/header (no dimensions, no quantities)
            let hasAnyNumber = lower.range(of: #"\d"#, options: .regularExpression) != nil
            let looksLikeHeader = !hasAnyNumber && !inSpecSection
                && lower.range(of: #"fence|fencing|outdoor|service|quality|integrity"#, options: .regularExpression) != nil
            if looksLikeHeader { continue }

            // Check if this looks like a fence spec line
            let isFenceSpec = fenceKeywords.contains(where: { lower.contains($0) })

            // Also match lines with dimensions like 6', 4', 8', or patterns like (185'), (60 lbs)
            let hasDimension = lower.range(of: #"\d+[''′]"#, options: .regularExpression) != nil
            let hasParenQty = lower.range(of: #"\(\d+.*?\)"#, options: .regularExpression) != nil
            let hasMultiplier = lower.range(of: #"^\s*\(?\d+\)?\s+"#, options: .regularExpression) != nil

            if isFenceSpec || ((inSpecSection || hasDimension) && (hasParenQty || hasMultiplier || isFenceSpec)) {
                let qty = extractSpecQuantity(from: trimmed)
                let name = cleanSpecName(trimmed)
                if name.count >= 3 {
                    items.append(ScannedItem(
                        name: name,
                        quantity: qty > 0 ? qty : 1,
                        unitPrice: 0,
                        extendedPrice: 0
                    ))
                }
            }
        }

        return items
    }

    // MARK: - Spec Quantity Extraction

    private static func extractSpecQuantity(from text: String) -> Double {
        // Match patterns like:
        // "(185')" -> 185, "(2) 4' Single Gates" -> 2
        // "6' Cedar Privacy (185')" -> 185 (footage in parens)
        // "(60 lbs)" -> skip (weight, not quantity)

        // Leading parenthesized count: (2) 4' Single Gates
        let leadingParenPattern = #"^\s*\((\d+)\)\s+"#
        if let regex = try? NSRegularExpression(pattern: leadingParenPattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text) {
            return Double(text[range]) ?? 0
        }

        // Footage in parentheses: (185') or (185 ft)
        let footagePattern = #"\((\d+(?:\.\d+)?)[''′]?\s*(?:ft|feet|LF|lf)?\)"#
        if let regex = try? NSRegularExpression(pattern: footagePattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text) {
            // Don't return if it's a weight (lbs)
            let fullMatch = Range(match.range, in: text).map { String(text[$0]) } ?? ""
            if !fullMatch.lowercased().contains("lb") {
                return Double(text[range]) ?? 0
            }
        }

        // Fall back to standard quantity extraction
        return extractQuantity(from: text)
    }

    // MARK: - Spec Name Cleaning

    private static func cleanSpecName(_ text: String) -> String {
        var name = text

        // Remove leading (N) pattern like "(2) "
        if let regex = try? NSRegularExpression(pattern: #"^\s*\(\d+\)\s*"#) {
            let range = NSRange(name.startIndex..., in: name)
            name = regex.stringByReplacingMatches(in: name, range: range, withTemplate: "")
        }

        // Keep the parenthesized details as part of the name but clean up
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)

        // Remove dollar amounts if any snuck in
        if let regex = try? NSRegularExpression(pattern: #"\$[\d,]+\.?\d{0,2}"#) {
            let range = NSRange(name.startIndex..., in: name)
            name = regex.stringByReplacingMatches(in: name, range: range, withTemplate: "")
        }

        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Largest Dollar Amount (fallback total)

    private static func extractLargestDollarAmount(from lines: [String]) -> Double {
        let dollarPattern = #"\$[\d,]+\.?\d{0,2}"#
        guard let dollarRegex = try? NSRegularExpression(pattern: dollarPattern) else { return 0 }

        var largest: Double = 0

        for line in lines {
            let lower = line.lowercased()
            // Skip deposit lines — we want the full price, not the deposit
            if lower.contains("deposit") { continue }

            let range = NSRange(line.startIndex..., in: line)
            let matches = dollarRegex.matches(in: line, range: range)
            for match in matches {
                if let r = Range(match.range, in: line) {
                    let raw = String(line[r])
                        .replacingOccurrences(of: "$", with: "")
                        .replacingOccurrences(of: ",", with: "")
                    if let val = Double(raw), val > largest {
                        largest = val
                    }
                }
            }
        }

        // Also look for amounts without $ sign near price-related words
        let priceWords = ["total", "price", "cost", "amount", "due", "balance"]
        for line in lines {
            let lower = line.lowercased()
            if lower.contains("deposit") { continue }
            if priceWords.contains(where: { lower.contains($0) }) {
                let numPattern = #"[\d,]+\.\d{2}"#
                if let regex = try? NSRegularExpression(pattern: numPattern) {
                    let range = NSRange(line.startIndex..., in: line)
                    let matches = regex.matches(in: line, range: range)
                    for match in matches {
                        if let r = Range(match.range, in: line) {
                            let raw = String(line[r]).replacingOccurrences(of: ",", with: "")
                            if let val = Double(raw), val > largest {
                                largest = val
                            }
                        }
                    }
                }
            }
        }

        return largest
    }

    // MARK: - Standard Helpers

    private static func extractQuantity(from text: String) -> Double {
        let patterns = [
            #"(\d+(?:\.\d+)?)\s*(?:EA|ea|PCS|pcs|PC|pc|EACH|each|x\s)"#,
            #"(?:QTY|Qty|qty)[:\s]*(\d+(?:\.\d+)?)"#,
            #"^\s*(\d+(?:\.\d+)?)\s+"#
        ]

        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range(at: 1), in: text) {
                return Double(text[range]) ?? 0
            }
        }
        return 0
    }

    private static func cleanItemName(_ text: String) -> String {
        var name = text

        let qtyPatterns = [
            #"^\s*\d+(?:\.\d+)?\s*(?:EA|ea|PCS|pcs|PC|pc|EACH|each)\s+"#,
            #"^\s*(?:QTY|Qty|qty)[:\s]*\d+(?:\.\d+)?\s+"#,
            #"^\s*\d+(?:\.\d+)?\s+x\s+"#,
            #"^\s*\d+(?:\.\d+)?\s+"#
        ]

        for pattern in qtyPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(name.startIndex..., in: name)
                name = regex.stringByReplacingMatches(in: name, range: range, withTemplate: "")
            }
        }

        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name
    }

    private static func extractDollarValue(from lines: [String], labels: [String]) -> Double {
        for line in lines {
            let lower = line.lowercased()
            for label in labels {
                if lower.contains(label) {
                    // Find dollar amount on this line
                    let pattern = #"\$[\d,]+\.?\d{0,2}"#
                    if let regex = try? NSRegularExpression(pattern: pattern),
                       let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                       let range = Range(match.range, in: line) {
                        let raw = String(line[range]).replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
                        return Double(raw) ?? 0
                    }

                    // No dollar sign — look for a number at the end
                    let numPattern = #"[\d,]+\.\d{2}\s*$"#
                    if let regex = try? NSRegularExpression(pattern: numPattern),
                       let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                       let range = Range(match.range, in: line) {
                        let raw = String(line[range]).replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
                        return Double(raw) ?? 0
                    }
                }
            }
        }
        return 0
    }

    private static func isDateLine(_ text: String) -> Bool {
        let datePatterns = [#"\d{1,2}/\d{1,2}/\d{2,4}"#, #"\d{1,2}-\d{1,2}-\d{2,4}"#]
        for pattern in datePatterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
                return true
            }
        }
        return false
    }

    // MARK: - Price Matching from PriceStore

    /// Match scanned items against the app's price list and fill in unit prices
    static func fillPricesFromStore(_ items: inout [ScannedItem]) {
        let catalog = buildPriceCatalog()
        guard !catalog.isEmpty else { return }

        for i in items.indices {
            // Skip items that already have a price from the scan
            if items[i].unitPrice > 0 { continue }

            if let match = bestMatch(for: items[i].name, in: catalog) {
                items[i].unitPrice = match.price
                items[i].extendedPrice = match.price * items[i].quantity
            }
        }
    }

    private struct CatalogEntry {
        let name: String
        let price: Double
        let keywords: [String]
    }

    private static func buildPriceCatalog() -> [CatalogEntry] {
        var catalog: [CatalogEntry] = []
        let store = PriceStore.shared
        let w = store.wood

        // Wood prices — build entries with keyword sets for fuzzy matching
        let woodEntries: [(String, Double, [String])] = [
            ("6' Pine Picket",       w.pinePicket6,    ["pine", "picket", "6"]),
            ("6' Cedar Picket",      w.cedarPicket6,   ["cedar", "picket", "6"]),
            ("8' Pine Picket",       w.pinePicket8,    ["pine", "picket", "8"]),
            ("8' Cedar Picket",      w.cedarPicket8,   ["cedar", "picket", "8"]),
            ("Pine 2x4x8 Rail",      w.pineRail,       ["pine", "rail", "2x4"]),
            ("Cedar 2x4x8 Rail",     w.cedarRail8,     ["cedar", "rail", "2x4x8", "8"]),
            ("Cedar 2x4x10 Rail",    w.cedarRail10,    ["cedar", "rail", "2x4x10", "10"]),
            ("4x4x8 Post",          w.post4x4x8,      ["4x4", "post", "line post"]),
            ("5x5x8 Post",          w.post5x5x8,      ["5x5", "post", "gate post"]),
            ("4x4x12 Post",         w.post4x4x12,     ["4x4x12", "post", "12"]),
            ("6x6x12 Post",         w.post6x6x12,     ["6x6", "post"]),
            ("Concrete 80lb",       w.concrete80lb,    ["concrete", "80"]),
            ("Hinge Set",           w.hingeSet,        ["hinge"]),
            ("Latch Kit",           w.latch,           ["latch"]),
            ("Drop Rod",            w.dropRod,         ["drop rod", "drop"]),
            ("Lag Screw",           w.lagScrew,        ["lag", "screw"]),
            ("Cedar 2x6x16 Cap",    w.cedarCap2x6x16, ["cap", "2x6"]),
            ("Cedar 1x4x8 Trim",    w.cedarTrim1x4,   ["trim", "1x4"]),
            ("Deck Screws",         w.deckScrewsPerLb, ["deck", "screw"]),
        ]

        for (name, price, kw) in woodEntries where price > 0 {
            catalog.append(CatalogEntry(name: name, price: price, keywords: kw))
        }

        // Chain link prices — add entries for each saved height/color combo
        for (key, prices) in store.chainLink {
            let comps = key.split(separator: "-", maxSplits: 1)
            guard comps.count == 2,
                  let heightInt = Int(comps[0]),
                  let height = FenceHeight(rawValue: heightInt),
                  let color = ChainLinkColor(rawValue: String(comps[1]))
            else { continue }

            let hLabel = height.label.lowercased()
            let cLabel = color.rawValue.lowercased()

            let clEntries: [(String, Double, [String])] = [
                ("Mesh Roll",          prices.meshPerRoll,     ["mesh", "roll", "chain link", "fabric"]),
                ("Top Rail",           prices.topRailPerStick, ["top rail", "rail"]),
                ("Terminal Post",      prices.terminalPost,    ["terminal", "end post", "corner post"]),
                ("Line Post",          prices.linePost,        ["line post"]),
                ("Tension Bar",        prices.tensionBar,      ["tension bar"]),
                ("Tension Band",       prices.tensionBand,     ["tension band"]),
                ("Brace Band",         prices.braceBand,       ["brace band"]),
                ("Rail End",           prices.railEnd,         ["rail end"]),
                ("Dome Cap",           prices.domeCap,         ["dome cap"]),
                ("Loop Cap",           prices.loopCap,         ["loop cap"]),
                ("Walk Gate",          prices.walkGate,        ["walk gate", "single gate", "pedestrian"]),
                ("Double Drive Gate",  prices.ddGate,          ["double gate", "double drive", "dd gate"]),
                ("Walk Gate Hardware",  prices.walkGateHardware, ["walk gate hardware"]),
                ("DD Gate Hardware",    prices.ddGateHardware,   ["double drive hardware", "dd gate hardware"]),
                ("Drop Rod",           prices.dropRod,          ["drop rod"]),
                ("Carriage Bolt",      prices.carriageBolt,     ["carriage bolt"]),
                ("Tie Wire",           prices.tieWire,          ["tie wire"]),
                ("Tension Wire",       prices.tensionWire,      ["tension wire"]),
                ("Hog Rings",          prices.hogRings,         ["hog ring"]),
            ]

            for (name, price, kw) in clEntries where price > 0 {
                var keywords = kw
                keywords.append(contentsOf: [hLabel, cLabel])
                catalog.append(CatalogEntry(name: "\(height.label) \(color.rawValue) \(name)", price: price, keywords: keywords))
            }
        }

        // Custom parts
        for part in CustomPartStore.shared.parts where part.unitPrice > 0 {
            let keywords = part.name.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count > 1 }
            catalog.append(CatalogEntry(name: part.name, price: part.unitPrice, keywords: keywords))
        }

        return catalog
    }

    private static func bestMatch(for scannedName: String, in catalog: [CatalogEntry]) -> CatalogEntry? {
        let lower = scannedName.lowercased()
        let scannedWords = lower
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 0 }

        var bestEntry: CatalogEntry?
        var bestScore: Int = 0

        for entry in catalog {
            var score = 0

            // Check each keyword against the scanned name
            for keyword in entry.keywords {
                if lower.contains(keyword) {
                    // Longer keywords are worth more (e.g., "chain link" > "post")
                    score += max(1, keyword.count / 2)
                }
            }

            // Bonus: check if scanned words appear in the catalog entry name
            let entryLower = entry.name.lowercased()
            for word in scannedWords where word.count > 2 {
                if entryLower.contains(word) {
                    score += 1
                }
            }

            // Need at least 2 points to be a reasonable match
            if score > bestScore && score >= 2 {
                bestScore = score
                bestEntry = entry
            }
        }

        return bestEntry
    }
}
