import Foundation
import PDFKit

struct BidImportResult {
    var customerName: String = ""
    var jobDescription: String = ""
    var detectedCategory: String = ""
    var items: [SavedLineItem] = []
    var salesTotal: Double = 0
    var taxTotal: Double = 0
    var grandTotal: Double = 0
}

enum BidImporter {

    static func parse(url: URL) -> BidImportResult? {
        guard url.startAccessingSecurityScopedResource() else { return nil }
        defer { url.stopAccessingSecurityScopedResource() }

        guard let doc = PDFDocument(url: url) else { return nil }

        var fullText = ""
        for i in 0..<doc.pageCount {
            if let page = doc.page(at: i), let text = page.string {
                fullText += text + "\n"
            }
        }

        guard !fullText.isEmpty else { return nil }
        return parseText(fullText)
    }

    static func parseText(_ text: String) -> BidImportResult {
        var result = BidImportResult()
        let lines = text.components(separatedBy: .newlines)
        let upper = text.uppercased()

        // Detect customer name from BILL TO block
        result.customerName = extractCustomerName(from: lines)

        // Detect job/PO description
        result.jobDescription = extractJobDescription(from: lines)

        // Detect fence category
        result.detectedCategory = detectCategory(from: upper, jobDesc: result.jobDescription)

        // Parse line items
        result.items = parseLineItems(from: lines)

        // Parse totals
        result.salesTotal = extractTotal(from: lines, label: "Sales Total") ?? 0
        result.taxTotal = extractTotal(from: lines, label: "Tax Total") ?? 0
        result.grandTotal = extractTotal(from: lines, label: "Total (USD)")
            ?? extractTotal(from: lines, label: "Total(USD)")
            ?? 0

        if result.grandTotal == 0 {
            result.grandTotal = result.salesTotal + result.taxTotal
        }

        return result
    }

    private static func extractCustomerName(from lines: [String]) -> String {
        for (i, line) in lines.enumerated() {
            if line.uppercased().contains("CUSTOMER P.O.") || line.uppercased().contains("CUSTOMER PO") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                let parts = trimmed.components(separatedBy: "CUSTOMER P.O.")
                if parts.count < 2 {
                    let parts2 = trimmed.components(separatedBy: "CUSTOMER PO")
                    if parts2.count >= 2 { return "" }
                }
                // Check next line for the PO value
                if i + 1 < lines.count {
                    let nextLine = lines[i + 1].trimmingCharacters(in: .whitespaces)
                    if !nextLine.isEmpty && !nextLine.uppercased().contains("PAYMENT")
                        && !nextLine.uppercased().contains("JOB NAME") {
                        // Extract name part before numbers/codes
                        let nameOnly = extractNamePortion(nextLine)
                        if !nameOnly.isEmpty { return nameOnly }
                    }
                }
            }
        }

        // Fallback: look for "BILL TO:" block
        for (i, line) in lines.enumerated() {
            if line.uppercased().contains("BILL TO") {
                for j in (i+1)..<min(i+4, lines.count) {
                    let candidate = lines[j].trimmingCharacters(in: .whitespaces)
                    if !candidate.isEmpty && !candidate.uppercased().contains("SHIP TO")
                        && candidate.count > 3 {
                        return candidate
                    }
                }
            }
        }

        return ""
    }

    private static func extractNamePortion(_ text: String) -> String {
        let cleaned = text.trimmingCharacters(in: .whitespaces)
        // Remove common suffixes like "4' blk", "5' gcl" etc
        let patterns = ["\\d+'\\s*\\w+$", "COD.*$", "Origin.*$"]
        var result = cleaned
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                result = regex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..., in: result), withTemplate: "")
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    private static func extractJobDescription(from lines: [String]) -> String {
        for (i, line) in lines.enumerated() {
            let u = line.uppercased().trimmingCharacters(in: .whitespaces)
            if u.contains("CUSTOMER P.O.") || u.contains("CUSTOMER PO") {
                // The PO value is often on the same line or next line
                // Look for the pattern after "NO."
                if let range = u.range(of: "NO.") ?? u.range(of: "NO") {
                    let after = String(u[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if !after.isEmpty && after.count > 2 { return after.lowercased().capitalized }
                }
                if i + 1 < lines.count {
                    let next = lines[i + 1].trimmingCharacters(in: .whitespaces)
                    if !next.isEmpty && !next.uppercased().contains("PAYMENT") {
                        return next
                    }
                }
            }
        }
        return ""
    }

    private static func detectCategory(from upper: String, jobDesc: String) -> String {
        let combined = upper + " " + jobDesc.uppercased()

        var height: FenceHeight?
        if combined.contains("X 48 X") || combined.contains("4'") || combined.contains("4 FT")
            || combined.contains("X4'") || combined.contains("4'H") {
            height = .four
        } else if combined.contains("X 60 X") || combined.contains("5'") || combined.contains("5 FT")
                    || combined.contains("X5'") || combined.contains("5'H") {
            height = .five
        } else if combined.contains("X 72 X") || combined.contains("6'") || combined.contains("6 FT")
                    || combined.contains("X6'") || combined.contains("6'H") {
            height = .six
        }

        // Check for wood fence indicators
        let woodKeywords = ["PICKET", "CEDAR", "PINE", "SHADOWBOX", "HORIZONTAL",
                           "CAP & TRIM", "CAP AND TRIM", "PRIVACY"]
        let isWood = woodKeywords.contains { combined.contains($0) }

        if isWood {
            if combined.contains("SHADOWBOX") { return WoodFenceStyle.shadowbox.rawValue }
            if combined.contains("HORIZONTAL") && combined.contains("8") { return WoodFenceStyle.horizontalCedar8.rawValue }
            if combined.contains("HORIZONTAL") { return WoodFenceStyle.horizontalCedar6.rawValue }
            if combined.contains("CAP") && combined.contains("TRIM") { return WoodFenceStyle.capAndTrim.rawValue }
            if combined.contains("CEDAR") && combined.contains("8") { return WoodFenceStyle.cedarPrivacy8.rawValue }
            if combined.contains("PINE") && combined.contains("8") { return WoodFenceStyle.pinePrivacy8.rawValue }
            if combined.contains("CEDAR") { return WoodFenceStyle.cedarPrivacy6.rawValue }
            if combined.contains("PINE") { return WoodFenceStyle.pinePrivacy6.rawValue }
            return WoodFenceStyle.cedarPrivacy6.rawValue
        }

        // Default to chain link
        let h = height ?? .four
        if combined.contains("BLACK") || combined.contains("BLK") {
            return "\(h.label) Chain Link"
        }
        return "\(h.label) Chain Link"
    }

    private static func parseLineItems(from lines: [String]) -> [SavedLineItem] {
        var items: [SavedLineItem] = []

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            let tokens = trimmed.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            guard tokens.count >= 5 else { continue }
            guard let _ = Int(tokens[0]) else { continue }

            // Last token = extended price, second to last = unit price
            guard let extPrice = Double(tokens.last ?? ""),
                  let unitPrice = Double(tokens[tokens.count - 2]) else { continue }

            // Find UOM
            let units = ["EA", "ROLL", "BG", "BAG"]
            var uomIndex: Int?
            for i in stride(from: tokens.count - 3, through: 2, by: -1) {
                if units.contains(tokens[i].uppercased()) {
                    uomIndex = i
                    break
                }
            }
            guard let ui = uomIndex, ui >= 3 else { continue }

            // Find quantity
            var qtyIndex: Int?
            for i in stride(from: ui - 1, through: 2, by: -1) {
                if Double(tokens[i]) != nil {
                    qtyIndex = i
                    break
                }
            }
            guard let qi = qtyIndex, qi >= 2 else { continue }

            let qty = Double(tokens[qi]) ?? 1
            let descTokens = Array(tokens[1..<qi])
            let desc = descTokens.joined(separator: " ")
            guard !desc.isEmpty else { continue }

            items.append(SavedLineItem(
                name: desc,
                quantity: qty,
                unitPrice: unitPrice,
                extendedPrice: extPrice
            ))
        }

        return items
    }

    private static func extractTotal(from lines: [String], label: String) -> Double? {
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.contains(label) {
                let parts = trimmed.components(separatedBy: ":").last?
                    .trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: ",", with: "") ?? ""
                if let value = Double(parts) { return value }

                // Try extracting last number from the line
                let tokens = trimmed.components(separatedBy: .whitespaces)
                for token in tokens.reversed() {
                    let cleaned = token.replacingOccurrences(of: ",", with: "")
                    if let value = Double(cleaned) { return value }
                }
            }
        }
        return nil
    }
}
