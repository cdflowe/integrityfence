import Foundation
import Compression

/// Updates an uploaded XLSX price training file when prices change in the app.
enum XLSXUpdater {

    // MARK: - Public API

    /// Finds the uploaded xlsx price file and updates prices from PriceStore.
    static func syncPricesToFile() {
        guard let fileURL = findUploadedPriceFile() else { return }
        let started = fileURL.startAccessingSecurityScopedResource()
        defer { if started { fileURL.stopAccessingSecurityScopedResource() } }

        guard var entries = readZIPEntries(from: fileURL) else { return }
        guard let ssData = entries["xl/sharedStrings.xml"] else { return }
        let sharedStrings = parseSharedStrings(data: ssData)

        // Build price map from PriceStore
        let priceMap = buildPriceMap()

        // Update Master sheet
        if let masterKey = findSheetKey(named: "Master", entries: entries, sharedStrings: sharedStrings),
           let sheetData = entries[masterKey] {
            if let updated = updateMasterSheet(data: sheetData, sharedStrings: sharedStrings, prices: priceMap) {
                entries[masterKey] = updated
            }
        }

        // Update Wood sheet
        if let woodKey = findSheetKey(named: "Wood", entries: entries, sharedStrings: sharedStrings),
           let sheetData = entries[woodKey] {
            if let updated = updateNamedSheet(data: sheetData, sharedStrings: sharedStrings, prices: priceMap) {
                entries[woodKey] = updated
            }
        }

        // Update Chain Link sheet
        if let clKey = findSheetKey(named: "Chain Link", entries: entries, sharedStrings: sharedStrings),
           let sheetData = entries[clKey] {
            if let updated = updateNamedSheet(data: sheetData, sharedStrings: sharedStrings, prices: priceMap) {
                entries[clKey] = updated
            }
        }

        // Write back
        writeZIP(entries: entries, to: fileURL)
    }

    /// Adds a custom part row to the uploaded xlsx file.
    static func addPartToFile(name: String, price: Double, section: String, fenceType: String) {
        guard let fileURL = findUploadedPriceFile() else { return }
        let started = fileURL.startAccessingSecurityScopedResource()
        defer { if started { fileURL.stopAccessingSecurityScopedResource() } }

        guard var entries = readZIPEntries(from: fileURL) else { return }
        let ssData = entries["xl/sharedStrings.xml"]
        var sharedStrings = ssData != nil ? parseSharedStrings(data: ssData!) : []

        // Determine target sheet
        let targetSheetName = fenceType == "wood" ? "Wood" : "Chain Link"
        let category = fenceType == "wood" ? "Wood" : "Chain Link"

        // Generate part ID
        let prefix = fenceType == "wood" ? "WD" : "CH"
        let partID = "\(prefix)-C\(Int.random(in: 100...999))"

        // Add to Master sheet
        if let masterKey = findSheetKey(named: "Master", entries: entries, sharedStrings: sharedStrings),
           let sheetData = entries[masterKey] {
            let result = addRowToSheet(
                data: sheetData,
                sharedStrings: &sharedStrings,
                ssEntryKey: "xl/sharedStrings.xml",
                entries: &entries,
                columns: [partID, category, name, "each", String(format: "%.2f", price)]
            )
            entries[masterKey] = result
        }

        // Add to type-specific sheet
        if let typeKey = findSheetKey(named: targetSheetName, entries: entries, sharedStrings: sharedStrings),
           let sheetData = entries[typeKey] {
            let result = addRowToSheet(
                data: sheetData,
                sharedStrings: &sharedStrings,
                ssEntryKey: "xl/sharedStrings.xml",
                entries: &entries,
                columns: [partID, name, "each", String(format: "%.2f", price)]
            )
            entries[typeKey] = result
        }

        // Update shared strings XML
        entries["xl/sharedStrings.xml"] = buildSharedStringsXML(sharedStrings)

        writeZIP(entries: entries, to: fileURL)
    }

    // MARK: - Find Uploaded File

    private static func findUploadedPriceFile() -> URL? {
        let sm = StorageManager.shared
        let folder = sm.priceLists

        let started = folder.startAccessingSecurityScopedResource()
        defer { if started { folder.stopAccessingSecurityScopedResource() } }

        let files = sm.filesIn(subfolder: folder)
        // Find most recent xlsx file
        return files
            .filter { $0.pathExtension.lowercased() == "xlsx" || $0.pathExtension.lowercased() == "xls" }
            .sorted { url1, url2 in
                let d1 = (try? FileManager.default.attributesOfItem(atPath: url1.path))?[.modificationDate] as? Date ?? .distantPast
                let d2 = (try? FileManager.default.attributesOfItem(atPath: url2.path))?[.modificationDate] as? Date ?? .distantPast
                return d1 > d2
            }
            .first
    }

    // MARK: - Build Price Map from App State

    private static func buildPriceMap() -> [String: Double] {
        var map: [String: Double] = [:]
        let store = PriceStore.shared
        let wood = store.wood

        // Wood parts P001-P021
        map["P001"] = wood.post4x4x8
        map["P002"] = wood.post5x5x8
        map["P003"] = wood.post4x4x12
        map["P004"] = wood.post6x6x12
        map["P005"] = wood.pinePicket6
        map["P006"] = wood.cedarPicket6
        map["P007"] = wood.pinePicket8
        map["P008"] = wood.cedarPicket8
        map["P009"] = wood.pineRail
        map["P010"] = wood.cedarRail8
        map["P011"] = wood.cedarRail10
        map["P012"] = wood.cedarCap2x6x16
        map["P013"] = wood.cedarTrim1x4
        map["P014"] = wood.deckScrewsPerLb
        map["P015"] = wood.nail175
        map["P016"] = wood.nail3
        map["P017"] = wood.lagScrew
        map["P018"] = wood.concrete80lb
        map["P019"] = wood.hingeSet
        map["P020"] = wood.latch
        map["P021"] = wood.dropRod
        map["P034"] = wood.singleGateSwingIn
        map["P035"] = wood.singleGateSwingOut
        map["P036"] = wood.doubleGateSwingIn
        map["P037"] = wood.doubleGateSwingOut

        // Chain link parts P022-P033 (use 4' Galvanized as reference)
        let cl = store.chainLinkPrices(height: .four, color: .galvanized)
        map["P022"] = cl.domeCap
        map["P023"] = cl.braceBand
        map["P024"] = cl.railEnd
        map["P025"] = cl.tensionBand
        map["P026"] = cl.loopCap
        map["P029"] = cl.tensionBar
        map["P030"] = cl.topRailPerStick
        map["P031"] = cl.meshPerRoll
        map["P032"] = cl.terminalPost
        map["P033"] = cl.linePost
        map["P038"] = cl.walkGateSwingIn
        map["P039"] = cl.walkGateSwingOut
        map["P040"] = cl.ddGateSwingIn
        map["P041"] = cl.ddGateSwingOut

        // Also build a name-based map for custom parts and non-Part# rows
        let customStore = CustomPartStore.shared
        for part in customStore.allParts {
            map["name:\(part.name.lowercased())"] = part.unitPrice
        }

        return map
    }

    // MARK: - Find Sheet Key by Name

    private static func findSheetKey(named targetName: String, entries: [String: Data], sharedStrings: [String]) -> String? {
        guard let wbData = entries["xl/workbook.xml"] else { return nil }
        let names = parseWorkbookNames(data: wbData)
        guard let index = names.firstIndex(where: { $0.lowercased().contains(targetName.lowercased()) }) else { return nil }
        return "xl/worksheets/sheet\(index + 1).xml"
    }

    // MARK: - Update Master Sheet (has Part# in column A, price in column E)

    private static func updateMasterSheet(data: Data, sharedStrings: [String], prices: [String: Double]) -> Data? {
        guard var xml = String(data: data, encoding: .utf8) else { return nil }

        // Parse each row, find Part# in col A, update price in col E
        let rowPattern = try! NSRegularExpression(pattern: #"<row\s+r="(\d+)"[^>]*>(.*?)</row>"#, options: .dotMatchesLineSeparators)
        let cellPattern = try! NSRegularExpression(pattern: #"<c\s+r="([A-Z]+)(\d+)"([^>]*)>(.*?)</c>"#, options: .dotMatchesLineSeparators)
        let valuePattern = try! NSRegularExpression(pattern: #"<v>(.*?)</v>"#, options: [])

        let rows = rowPattern.matches(in: xml, range: NSRange(xml.startIndex..., in: xml))

        var replacements: [(range: Range<String.Index>, newValue: String)] = []

        for rowMatch in rows {
            let rowContent = String(xml[Range(rowMatch.range(at: 2), in: xml)!])
            let cells = cellPattern.matches(in: rowContent, range: NSRange(rowContent.startIndex..., in: rowContent))

            var partID: String?
            var partName: String?

            for cellMatch in cells {
                let col = String(rowContent[Range(cellMatch.range(at: 1), in: rowContent)!])
                let cellAttrs = String(rowContent[Range(cellMatch.range(at: 3), in: rowContent)!])
                let cellContent = String(rowContent[Range(cellMatch.range(at: 4), in: rowContent)!])

                if col == "A" {
                    // Get Part ID
                    if let vMatch = valuePattern.firstMatch(in: cellContent, range: NSRange(cellContent.startIndex..., in: cellContent)) {
                        let val = String(cellContent[Range(vMatch.range(at: 1), in: cellContent)!])
                        if cellAttrs.contains("t=\"s\""), let idx = Int(val), idx < sharedStrings.count {
                            partID = sharedStrings[idx]
                        } else {
                            partID = val
                        }
                    }
                } else if col == "C" {
                    // Get part name for name-based matching
                    if let vMatch = valuePattern.firstMatch(in: cellContent, range: NSRange(cellContent.startIndex..., in: cellContent)) {
                        let val = String(cellContent[Range(vMatch.range(at: 1), in: cellContent)!])
                        if cellAttrs.contains("t=\"s\""), let idx = Int(val), idx < sharedStrings.count {
                            partName = sharedStrings[idx]
                        } else {
                            partName = val
                        }
                    }
                }
            }

            // Check if we have a price to update
            if let pid = partID, let newPrice = prices[pid] {
                // Find and replace the price value in the row content within the full XML
                let fullRowRange = Range(rowMatch.range(at: 2), in: xml)!
                let rowStr = String(xml[fullRowRange])

                // Find column E cell in this row and update its value
                if let updatedRow = updatePriceInRow(rowStr, column: "E", newPrice: newPrice) {
                    replacements.append((range: fullRowRange, newValue: updatedRow))
                }
            } else if let name = partName, let newPrice = prices["name:\(name.lowercased())"] {
                let fullRowRange = Range(rowMatch.range(at: 2), in: xml)!
                let rowStr = String(xml[fullRowRange])
                if let updatedRow = updatePriceInRow(rowStr, column: "E", newPrice: newPrice) {
                    replacements.append((range: fullRowRange, newValue: updatedRow))
                }
            }
        }

        // Apply replacements in reverse order to preserve ranges
        for replacement in replacements.reversed() {
            xml.replaceSubrange(replacement.range, with: replacement.newValue)
        }

        return xml.data(using: .utf8)
    }

    // MARK: - Update Named Sheet (price in last numeric column)

    private static func updateNamedSheet(data: Data, sharedStrings: [String], prices: [String: Double]) -> Data? {
        guard var xml = String(data: data, encoding: .utf8) else { return nil }

        let rowPattern = try! NSRegularExpression(pattern: #"<row\s+r="(\d+)"[^>]*>(.*?)</row>"#, options: .dotMatchesLineSeparators)
        let cellPattern = try! NSRegularExpression(pattern: #"<c\s+r="([A-Z]+)(\d+)"([^>]*)>(.*?)</c>"#, options: .dotMatchesLineSeparators)
        let valuePattern = try! NSRegularExpression(pattern: #"<v>(.*?)</v>"#, options: [])

        let rows = rowPattern.matches(in: xml, range: NSRange(xml.startIndex..., in: xml))
        var replacements: [(range: Range<String.Index>, newValue: String)] = []

        for rowMatch in rows {
            let rowContent = String(xml[Range(rowMatch.range(at: 2), in: xml)!])
            let cells = cellPattern.matches(in: rowContent, range: NSRange(rowContent.startIndex..., in: rowContent))

            var partID: String?
            var partName: String?
            var priceColumn: String?

            // First pass: find Part# (col A) and part name (col B), determine price column
            for cellMatch in cells {
                let col = String(rowContent[Range(cellMatch.range(at: 1), in: rowContent)!])
                let cellAttrs = String(rowContent[Range(cellMatch.range(at: 3), in: rowContent)!])
                let cellContent = String(rowContent[Range(cellMatch.range(at: 4), in: rowContent)!])

                if let vMatch = valuePattern.firstMatch(in: cellContent, range: NSRange(cellContent.startIndex..., in: cellContent)) {
                    let val = String(cellContent[Range(vMatch.range(at: 1), in: cellContent)!])
                    let resolved: String
                    if cellAttrs.contains("t=\"s\""), let idx = Int(val), idx < sharedStrings.count {
                        resolved = sharedStrings[idx]
                    } else {
                        resolved = val
                    }

                    if col == "A" {
                        partID = resolved
                    } else if col == "B" {
                        partName = resolved
                    }

                    // Track last column with a numeric value as price column
                    if Double(resolved) != nil && !cellAttrs.contains("t=\"s\"") {
                        priceColumn = col
                    }
                }
            }

            guard let pCol = priceColumn else { continue }

            var newPrice: Double?
            if let pid = partID, let p = prices[pid] { newPrice = p }
            if newPrice == nil, let name = partName, let p = prices["name:\(name.lowercased())"] { newPrice = p }

            if let price = newPrice {
                let fullRowRange = Range(rowMatch.range(at: 2), in: xml)!
                let rowStr = String(xml[fullRowRange])
                if let updatedRow = updatePriceInRow(rowStr, column: pCol, newPrice: price) {
                    replacements.append((range: fullRowRange, newValue: updatedRow))
                }
            }
        }

        for replacement in replacements.reversed() {
            xml.replaceSubrange(replacement.range, with: replacement.newValue)
        }

        return xml.data(using: .utf8)
    }

    // MARK: - Update Price Value in a Row XML

    private static func updatePriceInRow(_ rowXML: String, column: String, newPrice: Double) -> String? {
        let cellPattern = try! NSRegularExpression(
            pattern: #"(<c\s+r=")"# + column + #"(\d+)"([^>]*)><v>)(.*?)(</v></c>)"#,
            options: []
        )

        guard let match = cellPattern.firstMatch(in: rowXML, range: NSRange(rowXML.startIndex..., in: rowXML)) else {
            return nil
        }

        let prefix = String(rowXML[Range(match.range(at: 1), in: rowXML)!])
        let suffix = String(rowXML[Range(match.range(at: 5), in: rowXML)!])
        let priceStr = formatPrice(newPrice)

        var result = rowXML
        let fullRange = Range(match.range, in: rowXML)!
        result.replaceSubrange(fullRange, with: prefix + priceStr + suffix)
        return result
    }

    // MARK: - Add Row to Sheet

    private static func addRowToSheet(data: Data, sharedStrings: inout [String],
                                       ssEntryKey: String, entries: inout [String: Data],
                                       columns: [String]) -> Data {
        guard var xml = String(data: data, encoding: .utf8) else { return data }

        // Find the last row number
        let rowPattern = try! NSRegularExpression(pattern: #"<row\s+r="(\d+)""#, options: [])
        let matches = rowPattern.matches(in: xml, range: NSRange(xml.startIndex..., in: xml))
        var maxRow = 0
        for m in matches {
            if let r = Int(String(xml[Range(m.range(at: 1), in: xml)!])) {
                maxRow = max(maxRow, r)
            }
        }

        let newRow = maxRow + 1
        var rowXML = "<row r=\"\(newRow)\">"

        let colLetters = ["A", "B", "C", "D", "E", "F", "G", "H"]
        for (i, value) in columns.enumerated() where i < colLetters.count {
            let col = colLetters[i]
            let ref = "\(col)\(newRow)"

            if let numVal = Double(value) {
                // Numeric cell
                rowXML += "<c r=\"\(ref)\"><v>\(formatPrice(numVal))</v></c>"
            } else {
                // String cell - add to shared strings
                let ssIndex = sharedStrings.count
                sharedStrings.append(value)
                rowXML += "<c r=\"\(ref)\" t=\"s\"><v>\(ssIndex)</v></c>"
            }
        }

        rowXML += "</row>"

        // Insert before </sheetData>
        if let insertPoint = xml.range(of: "</sheetData>") {
            xml.insert(contentsOf: rowXML, at: insertPoint.lowerBound)
        }

        return xml.data(using: .utf8) ?? data
    }

    // MARK: - Shared Strings XML Builder

    private static func buildSharedStringsXML(_ strings: [String]) -> Data {
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        xml += "<sst xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" count=\"\(strings.count)\" uniqueCount=\"\(strings.count)\">"
        for s in strings {
            let escaped = s.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
            xml += "<si><t>\(escaped)</t></si>"
        }
        xml += "</sst>"
        return xml.data(using: .utf8)!
    }

    // MARK: - ZIP Reader (reuse logic from XLSXReader)

    private static func readZIPEntries(from url: URL) -> [String: Data]? {
        guard let zipData = try? Data(contentsOf: url) else { return nil }
        var entries: [String: Data] = [:]
        var offset = 0
        let bytes = [UInt8](zipData)
        let count = bytes.count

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
            } else if compressedSize == 0 && !fileName.hasSuffix("/") {
                entries[fileName] = Data()
            }

            offset = dataStart + compressedSize
        }

        return entries.isEmpty ? nil : entries
    }

    private static func decompressDeflate(_ data: Data, expectedSize: Int) -> Data? {
        let bufferSize = max(expectedSize * 2, 65536)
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

    // MARK: - ZIP Writer (stored/uncompressed for simplicity)

    private static func writeZIP(entries: [String: Data], to url: URL) {
        var zipData = Data()
        var centralDirectory = Data()
        var fileCount: UInt16 = 0

        let sortedKeys = entries.keys.sorted()

        for name in sortedKeys {
            guard let fileData = entries[name] else { continue }
            let nameData = name.data(using: .utf8)!
            let offset = UInt32(zipData.count)

            let crc = crc32Checksum(fileData)

            // Local file header
            var localHeader = Data()
            localHeader.appendUInt32(0x04034b50) // signature
            localHeader.appendUInt16(20)          // version needed
            localHeader.appendUInt16(0)           // flags
            localHeader.appendUInt16(0)           // compression: stored
            localHeader.appendUInt16(0)           // mod time
            localHeader.appendUInt16(0)           // mod date
            localHeader.appendUInt32(crc)         // CRC-32
            localHeader.appendUInt32(UInt32(fileData.count)) // compressed size
            localHeader.appendUInt32(UInt32(fileData.count)) // uncompressed size
            localHeader.appendUInt16(UInt16(nameData.count)) // name length
            localHeader.appendUInt16(0)           // extra length

            zipData.append(localHeader)
            zipData.append(nameData)
            zipData.append(fileData)

            // Central directory entry
            var cdEntry = Data()
            cdEntry.appendUInt32(0x02014b50) // signature
            cdEntry.appendUInt16(20)          // version made by
            cdEntry.appendUInt16(20)          // version needed
            cdEntry.appendUInt16(0)           // flags
            cdEntry.appendUInt16(0)           // compression: stored
            cdEntry.appendUInt16(0)           // mod time
            cdEntry.appendUInt16(0)           // mod date
            cdEntry.appendUInt32(crc)         // CRC-32
            cdEntry.appendUInt32(UInt32(fileData.count)) // compressed size
            cdEntry.appendUInt32(UInt32(fileData.count)) // uncompressed size
            cdEntry.appendUInt16(UInt16(nameData.count)) // name length
            cdEntry.appendUInt16(0)           // extra length
            cdEntry.appendUInt16(0)           // comment length
            cdEntry.appendUInt16(0)           // disk number
            cdEntry.appendUInt16(0)           // internal attrs
            cdEntry.appendUInt32(0)           // external attrs
            cdEntry.appendUInt32(offset)      // local header offset

            cdEntry.append(nameData)
            centralDirectory.append(cdEntry)
            fileCount += 1
        }

        let cdOffset = UInt32(zipData.count)
        zipData.append(centralDirectory)

        // End of central directory
        var eocd = Data()
        eocd.appendUInt32(0x06054b50) // signature
        eocd.appendUInt16(0)           // disk number
        eocd.appendUInt16(0)           // cd disk number
        eocd.appendUInt16(fileCount)   // entries on disk
        eocd.appendUInt16(fileCount)   // total entries
        eocd.appendUInt32(UInt32(centralDirectory.count)) // cd size
        eocd.appendUInt32(cdOffset)    // cd offset
        eocd.appendUInt16(0)           // comment length

        zipData.append(eocd)

        try? zipData.write(to: url, options: .atomic)
    }

    // MARK: - CRC-32

    private static func crc32Checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc >> 1) ^ (crc & 1 != 0 ? 0xEDB88320 : 0)
            }
        }
        return crc ^ 0xFFFFFFFF
    }

    // MARK: - Workbook Parser

    private static func parseWorkbookNames(data: Data) -> [String] {
        class WBParser: NSObject, XMLParserDelegate {
            var names: [String] = []
            func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
                if name == "sheet", let n = attributes["name"] { names.append(n) }
            }
        }
        let parser = WBParser()
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = parser
        xmlParser.parse()
        return parser.names
    }

    // MARK: - Shared Strings Parser

    private static func parseSharedStrings(data: Data) -> [String] {
        class SSParser: NSObject, XMLParserDelegate {
            var strings: [String] = []
            private var current = ""
            private var inSI = false
            private var full = ""

            func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
                if name == "si" { inSI = true; full = "" }
                if name == "t" { current = "" }
            }
            func parser(_ parser: XMLParser, foundCharacters string: String) { current += string }
            func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
                if name == "t" && inSI { full += current }
                if name == "si" { strings.append(full); inSI = false }
            }
        }
        let parser = SSParser()
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = parser
        xmlParser.parse()
        return parser.strings
    }

    // MARK: - Helpers

    private static func formatPrice(_ val: Double) -> String {
        if val == 0 { return "0" }
        if val < 1 { return String(format: "%.3f", val) }
        return String(format: "%.2f", val)
    }
}

// MARK: - Data Extensions for ZIP Writing

private extension Data {
    mutating func appendUInt16(_ value: UInt16) {
        var v = value.littleEndian
        append(Data(bytes: &v, count: 2))
    }
    mutating func appendUInt32(_ value: UInt32) {
        var v = value.littleEndian
        append(Data(bytes: &v, count: 4))
    }
}
