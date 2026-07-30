import Foundation

struct UploadedDocument: Codable, Identifiable {
    let id: UUID
    let name: String
    let date: Date
    let type: DocType
    let detail: String

    enum DocType: String, Codable {
        case priceList
        case saleOrder
    }

    init(name: String, type: DocType, detail: String) {
        self.id = UUID()
        self.date = Date()
        self.name = name
        self.type = type
        self.detail = detail
    }
}

@Observable
class UploadedDocStore {
    static let shared = UploadedDocStore()
    var documents: [UploadedDocument] = []
    private let key = "uploadedDocuments"

    init() { load() }

    var priceLists: [UploadedDocument] {
        documents.filter { $0.type == .priceList }
    }

    var saleOrders: [UploadedDocument] {
        documents.filter { $0.type == .saleOrder }
    }

    func add(_ doc: UploadedDocument) {
        documents.insert(doc, at: 0)
        persist()
    }

    func delete(_ doc: UploadedDocument) {
        documents.removeAll { $0.id == doc.id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(documents) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([UploadedDocument].self, from: data) {
            documents = decoded
        }
    }
}

@Observable
class PriceStore {
    static let shared = PriceStore()

    var chainLink: [String: ChainLinkPriceSet] = [:]
    var wood: WoodPriceSet = WoodPriceSet()

    private let chainLinkKey = "chainLinkPrices"
    private let woodKey = "woodPrices"

    var hasPrices: Bool {
        !chainLink.isEmpty || wood.pinePicket6 > 0 || wood.cedarPicket6 > 0 || wood.post4x4x8 > 0
    }

    init() {
        load()
    }

    func chainLinkPrices(height: FenceHeight, color: ChainLinkColor) -> ChainLinkPriceSet {
        let key = "\(height.rawValue)-\(color.rawValue)"
        return chainLink[key] ?? ChainLinkPriceSet.zero()
    }

    func setChainLinkPrices(_ prices: ChainLinkPriceSet, height: FenceHeight, color: ChainLinkColor) {
        let key = "\(height.rawValue)-\(color.rawValue)"
        chainLink[key] = prices

        // Propagate shared parts (same product regardless of height) to other heights of same color
        for otherHeight in FenceHeight.allCases where otherHeight != height {
            let otherKey = "\(otherHeight.rawValue)-\(color.rawValue)"
            var other = chainLink[otherKey] ?? ChainLinkPriceSet.zero()

            // Hardware — identical product across all heights
            other.tensionBar = prices.tensionBar
            other.tensionBand = prices.tensionBand
            other.braceBand = prices.braceBand
            other.railEnd = prices.railEnd
            other.domeCap = prices.domeCap
            other.loopCap = prices.loopCap
            other.carriageBolt = prices.carriageBolt
            other.tieWire = prices.tieWire
            other.hogRings = prices.hogRings

            // Rail & wire — same product across heights
            other.topRailPerStick = prices.topRailPerStick
            other.tensionWire = prices.tensionWire

            // Gate hardware — same product across heights
            other.walkGateHardware = prices.walkGateHardware
            other.ddGateHardware = prices.ddGateHardware
            other.dropRod = prices.dropRod
            other.walkGateSwingIn = prices.walkGateSwingIn
            other.walkGateSwingOut = prices.walkGateSwingOut
            other.ddGateSwingIn = prices.ddGateSwingIn
            other.ddGateSwingOut = prices.ddGateSwingOut

            chainLink[otherKey] = other
        }

        save()
    }

    func resetChainLink(height: FenceHeight, color: ChainLinkColor) {
        let key = "\(height.rawValue)-\(color.rawValue)"
        chainLink.removeValue(forKey: key)
        save()
    }

    func resetAllPrices() {
        chainLink.removeAll()
        wood = WoodPriceSet()
        save()

        // Also clear any custom part prices stored by part ID
        let defaults = UserDefaults.standard
        let allKeys = defaults.dictionaryRepresentation().keys
        for key in allKeys where key.hasPrefix("customPartPrice_") {
            defaults.removeObject(forKey: key)
        }
    }

    func saveWood() {
        save()
    }

    func resetWood() {
        wood = WoodPriceSet()
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(chainLink) {
            UserDefaults.standard.set(data, forKey: chainLinkKey)
        }
        if let data = try? JSONEncoder().encode(wood) {
            UserDefaults.standard.set(data, forKey: woodKey)
        }
        // Sync changes back to uploaded price sheet
        Task.detached(priority: .utility) {
            await MainActor.run { XLSXUpdater.syncPricesToFile() }
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: chainLinkKey),
           let decoded = try? JSONDecoder().decode([String: ChainLinkPriceSet].self, from: data) {
            chainLink = decoded
        }
        if let data = UserDefaults.standard.data(forKey: woodKey),
           let decoded = try? JSONDecoder().decode(WoodPriceSet.self, from: data) {
            wood = decoded
        }
        // No migration needed — all prices start at $0 until a price sheet is uploaded
        if false {
            _ = ""  // placeholder to maintain code structure
        }
    }
}

struct ChainLinkPriceSet: Codable, Equatable {
    var meshPerRoll: Double
    var topRailPerStick: Double
    var terminalPost: Double
    var linePost: Double
    var tensionBar: Double
    var railEnd: Double
    var tensionBand: Double
    var braceBand: Double
    var domeCap: Double
    var loopCap: Double
    var walkGate: Double
    var ddGate: Double
    var walkGateHardware: Double
    var ddGateHardware: Double
    var dropRod: Double
    var walkGateSwingIn: Double
    var walkGateSwingOut: Double
    var ddGateSwingIn: Double
    var ddGateSwingOut: Double
    var carriageBolt: Double
    var tieWire: Double
    var tensionWire: Double
    var hogRings: Double

    init(meshPerRoll: Double, topRailPerStick: Double, terminalPost: Double, linePost: Double,
         tensionBar: Double, railEnd: Double, tensionBand: Double, braceBand: Double,
         domeCap: Double, loopCap: Double, walkGate: Double, ddGate: Double,
         walkGateHardware: Double, ddGateHardware: Double, dropRod: Double,
         walkGateSwingIn: Double = 0, walkGateSwingOut: Double = 0,
         ddGateSwingIn: Double = 0, ddGateSwingOut: Double = 0,
         carriageBolt: Double, tieWire: Double, tensionWire: Double, hogRings: Double) {
        self.meshPerRoll = meshPerRoll; self.topRailPerStick = topRailPerStick
        self.terminalPost = terminalPost; self.linePost = linePost
        self.tensionBar = tensionBar; self.railEnd = railEnd
        self.tensionBand = tensionBand; self.braceBand = braceBand
        self.domeCap = domeCap; self.loopCap = loopCap
        self.walkGate = walkGate; self.ddGate = ddGate
        self.walkGateHardware = walkGateHardware; self.ddGateHardware = ddGateHardware
        self.dropRod = dropRod
        self.walkGateSwingIn = walkGateSwingIn; self.walkGateSwingOut = walkGateSwingOut
        self.ddGateSwingIn = ddGateSwingIn; self.ddGateSwingOut = ddGateSwingOut
        self.carriageBolt = carriageBolt; self.tieWire = tieWire
        self.tensionWire = tensionWire; self.hogRings = hogRings
    }

    // Backward-compatible decoder for new swing fields
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        meshPerRoll = try c.decode(Double.self, forKey: .meshPerRoll)
        topRailPerStick = try c.decode(Double.self, forKey: .topRailPerStick)
        terminalPost = try c.decode(Double.self, forKey: .terminalPost)
        linePost = try c.decode(Double.self, forKey: .linePost)
        tensionBar = try c.decode(Double.self, forKey: .tensionBar)
        railEnd = try c.decode(Double.self, forKey: .railEnd)
        tensionBand = try c.decode(Double.self, forKey: .tensionBand)
        braceBand = try c.decode(Double.self, forKey: .braceBand)
        domeCap = try c.decode(Double.self, forKey: .domeCap)
        loopCap = try c.decode(Double.self, forKey: .loopCap)
        walkGate = try c.decode(Double.self, forKey: .walkGate)
        ddGate = try c.decode(Double.self, forKey: .ddGate)
        walkGateHardware = try c.decode(Double.self, forKey: .walkGateHardware)
        ddGateHardware = try c.decode(Double.self, forKey: .ddGateHardware)
        dropRod = try c.decode(Double.self, forKey: .dropRod)
        walkGateSwingIn = (try? c.decode(Double.self, forKey: .walkGateSwingIn)) ?? 0
        walkGateSwingOut = (try? c.decode(Double.self, forKey: .walkGateSwingOut)) ?? 0
        ddGateSwingIn = (try? c.decode(Double.self, forKey: .ddGateSwingIn)) ?? 0
        ddGateSwingOut = (try? c.decode(Double.self, forKey: .ddGateSwingOut)) ?? 0
        carriageBolt = try c.decode(Double.self, forKey: .carriageBolt)
        tieWire = try c.decode(Double.self, forKey: .tieWire)
        tensionWire = try c.decode(Double.self, forKey: .tensionWire)
        hogRings = try c.decode(Double.self, forKey: .hogRings)
    }

    static func zero() -> ChainLinkPriceSet {
        ChainLinkPriceSet(
            meshPerRoll: 0, topRailPerStick: 0, terminalPost: 0, linePost: 0,
            tensionBar: 0, railEnd: 0, tensionBand: 0, braceBand: 0,
            domeCap: 0, loopCap: 0, walkGate: 0, ddGate: 0,
            walkGateHardware: 0, ddGateHardware: 0, dropRod: 0,
            carriageBolt: 0, tieWire: 0, tensionWire: 0, hogRings: 0
        )
    }

    static func defaults(height: FenceHeight, color: ChainLinkColor) -> ChainLinkPriceSet {
        let p = ChainLinkCalculator.pricing(height: height, color: color)
        return ChainLinkPriceSet(
            meshPerRoll: p.meshPerRoll, topRailPerStick: p.topRailPerStick,
            terminalPost: p.terminalPost, linePost: p.linePost,
            tensionBar: p.tensionBar, railEnd: p.railEnd,
            tensionBand: p.tensionBand, braceBand: p.braceBand,
            domeCap: p.domeCap, loopCap: p.loopCap,
            walkGate: p.walkGate, ddGate: p.ddGate,
            walkGateHardware: p.walkGateHardware, ddGateHardware: p.ddGateHardware,
            dropRod: p.dropRod,
            walkGateSwingIn: p.walkGateSwingIn, walkGateSwingOut: p.walkGateSwingOut,
            ddGateSwingIn: p.ddGateSwingIn, ddGateSwingOut: p.ddGateSwingOut,
            carriageBolt: p.carriageBolt,
            tieWire: p.tieWire, tensionWire: p.tensionWire, hogRings: p.hogRings
        )
    }

    func toPricing() -> ChainLinkCalculator.Pricing {
        ChainLinkCalculator.Pricing(
            meshPerRoll: meshPerRoll, topRailPerStick: topRailPerStick,
            terminalPost: terminalPost, linePost: linePost,
            tensionBar: tensionBar, railEnd: railEnd,
            tensionBand: tensionBand, braceBand: braceBand,
            domeCap: domeCap, loopCap: loopCap,
            walkGate: walkGate, ddGate: ddGate,
            walkGateHardware: walkGateHardware, ddGateHardware: ddGateHardware,
            dropRod: dropRod,
            walkGateSwingIn: walkGateSwingIn, walkGateSwingOut: walkGateSwingOut,
            ddGateSwingIn: ddGateSwingIn, ddGateSwingOut: ddGateSwingOut,
            carriageBolt: carriageBolt,
            tieWire: tieWire, tensionWire: tensionWire, hogRings: hogRings
        )
    }
}

// Stub type — WebPriceScraper removed for App Store compliance
struct ScrapedProduct: Identifiable {
    let id = UUID()
    let name: String
    let price: Double
}

@Observable
class WebsiteStore {
    static let shared = WebsiteStore()
    var websites: [SupplierWebsite] = []
    private let key = "supplierWebsites"

    init() { load() }

    func add(name: String, url: String) {
        var cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanURL.hasPrefix("http://") && !cleanURL.hasPrefix("https://") {
            cleanURL = "https://\(cleanURL)"
        }
        websites.append(SupplierWebsite(name: name, urlString: cleanURL))
        persist()
    }

    func delete(_ site: SupplierWebsite) {
        websites.removeAll { $0.id == site.id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(websites) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([SupplierWebsite].self, from: data) {
            websites = decoded
        }
    }
}

struct SupplierWebsite: Codable, Identifiable {
    let id: UUID
    let name: String
    let urlString: String

    init(name: String, urlString: String) {
        self.id = UUID()
        self.name = name
        self.urlString = urlString
    }

    var url: URL? { URL(string: urlString) }
}

struct PricePart: Identifiable {
    let id: String
    let name: String
    let category: String
    let price: Double
}

extension PriceStore {
    func allParts() -> [PricePart] {
        var parts: [PricePart] = []
        for (key, prices) in chainLink {
            let comps = key.split(separator: "-", maxSplits: 1)
            guard comps.count == 2,
                  let heightInt = Int(comps[0]),
                  let height = FenceHeight(rawValue: heightInt),
                  let color = ChainLinkColor(rawValue: String(comps[1]))
            else { continue }
            let prefix = "\(height.label) \(color.rawValue)"
            let items: [(String, Double)] = [
                ("Mesh (50' roll)", prices.meshPerRoll),
                ("Top Rail (21')", prices.topRailPerStick),
                ("Tension Wire (500')", prices.tensionWire),
                ("Terminal Post 2-3/8\"", prices.terminalPost),
                ("Line Post 1-5/8\"", prices.linePost),
                ("Tension Bar", prices.tensionBar),
                ("Tension Band", prices.tensionBand),
                ("Brace Band", prices.braceBand),
                ("Rail End", prices.railEnd),
                ("Dome Cap", prices.domeCap),
                ("Loop Cap", prices.loopCap),
                ("Carriage Bolt", prices.carriageBolt),
                ("Tie Wire", prices.tieWire),
                ("Hog Rings (500)", prices.hogRings),
                ("Walk Gate", prices.walkGate),
                ("Walk Gate Hardware", prices.walkGateHardware),
                ("Double Drive Gate", prices.ddGate),
                ("DD Gate Hardware", prices.ddGateHardware),
                ("Drop Rod", prices.dropRod),
                ("Walk Gate Swing In", prices.walkGateSwingIn),
                ("Walk Gate Swing Out", prices.walkGateSwingOut),
                ("DD Gate Swing In", prices.ddGateSwingIn),
                ("DD Gate Swing Out", prices.ddGateSwingOut),
            ]
            for (name, price) in items where price > 0 {
                parts.append(PricePart(id: "\(key)-\(name)", name: name, category: prefix, price: price))
            }
        }
        let w = wood
        let woodItems: [(String, Double)] = [
            ("6' Pine Picket", w.pinePicket6), ("6' Cedar Picket", w.cedarPicket6),
            ("8' Pine Picket", w.pinePicket8), ("8' Cedar Picket", w.cedarPicket8),
            ("Pine 2x4x8 Rail", w.pineRail), ("Cedar 2x4x8 Rail", w.cedarRail8),
            ("Cedar 2x4x10 Rail", w.cedarRail10),
            ("4x4x8 Post", w.post4x4x8), ("5x5x8 Post", w.post5x5x8),
            ("4x4x12 Post", w.post4x4x12), ("6x6x12 Post", w.post6x6x12),
            ("Concrete 80lb", w.concrete80lb),
            ("1-3/4\" Nail", w.nail175), ("3\" Nail", w.nail3),
            ("Hinge Set", w.hingeSet), ("Latch Kit", w.latch),
            ("Drop Rod", w.dropRod),
            ("Single Gate Swing In", w.singleGateSwingIn), ("Single Gate Swing Out", w.singleGateSwingOut),
            ("Double Gate Swing In", w.doubleGateSwingIn), ("Double Gate Swing Out", w.doubleGateSwingOut),
            ("Lag Screw", w.lagScrew),
            ("Cedar 2x6x16 Cap", w.cedarCap2x6x16), ("Cedar 1x4x8 Trim", w.cedarTrim1x4),
            ("Deck Screws (per lb)", w.deckScrewsPerLb),
        ]
        for (name, price) in woodItems where price > 0 {
            parts.append(PricePart(id: "wood-\(name)", name: name, category: "Wood", price: price))
        }
        return parts
    }
}

@Observable
class ComparisonStore {
    static let shared = ComparisonStore()
    var entries: [String: [String: Double]] = [:]
    private let key = "priceComparisons"

    init() { load() }

    func price(forPart partID: String, website: String) -> Double? {
        entries[partID]?[website]
    }

    func setPrice(_ price: Double, forPart partID: String, website: String) {
        if entries[partID] == nil { entries[partID] = [:] }
        entries[partID]?[website] = price
        persist()
    }

    func removePrice(forPart partID: String, website: String) {
        entries[partID]?.removeValue(forKey: website)
        if entries[partID]?.isEmpty == true { entries[partID] = nil }
        persist()
    }

    func websitePrices(forPart partID: String) -> [(websiteID: String, price: Double)] {
        guard let map = entries[partID] else { return [] }
        return map.map { (websiteID: $0.key, price: $0.value) }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([String: [String: Double]].self, from: data) {
            entries = decoded
        }
    }
}

// MARK: - Custom Parts

struct CustomPart: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var unitPrice: Double
    var unit: String
    var section: String       // e.g. "Pickets", "Posts", "Hardware", "Gates", etc.
    var fenceType: String     // "wood" or "chainLink"
    var perUnit: String       // "perFoot", "perPost", "perSection", "perJob"
    var qtyPerUnit: Double    // e.g. 1.0 = 1 per foot, 0.5 = 1 per 2 feet

    init(name: String, unitPrice: Double, unit: String = "each", section: String,
         fenceType: String, perUnit: String = "perJob", qtyPerUnit: Double = 1.0) {
        self.id = UUID()
        self.name = name
        self.unitPrice = unitPrice
        self.unit = unit
        self.section = section
        self.fenceType = fenceType
        self.perUnit = perUnit
        self.qtyPerUnit = qtyPerUnit
    }
}

@Observable
class CustomPartStore {
    static let shared = CustomPartStore()
    var parts: [CustomPart] = []
    private let key = "customParts"

    init() { load() }

    var woodParts: [CustomPart] {
        parts.filter { $0.fenceType == "wood" }
    }

    var chainLinkParts: [CustomPart] {
        parts.filter { $0.fenceType == "chainLink" }
    }

    var allParts: [CustomPart] { parts }

    func parts(forSection section: String, fenceType: String) -> [CustomPart] {
        parts.filter { $0.section == section && $0.fenceType == fenceType }
    }

    func add(_ part: CustomPart) {
        parts.append(part)
        save()
        // Sync to uploaded price sheet
        Task.detached(priority: .utility) {
            await MainActor.run { XLSXUpdater.addPartToFile(name: part.name, price: part.unitPrice, section: part.section, fenceType: part.fenceType) }
        }
    }

    func update(_ part: CustomPart) {
        if let idx = parts.firstIndex(where: { $0.id == part.id }) {
            parts[idx] = part
            save()
            // Sync to uploaded price sheet
            Task.detached(priority: .utility) {
                await MainActor.run { XLSXUpdater.syncPricesToFile() }
            }
        }
    }

    func delete(_ part: CustomPart) {
        parts.removeAll { $0.id == part.id }
        save()
    }

    func updateByName(name: String, fenceType: String, newPrice: Double) {
        let normalized = name.trimmingCharacters(in: .whitespaces).lowercased()
        for i in parts.indices {
            if parts[i].fenceType == fenceType &&
               parts[i].name.trimmingCharacters(in: .whitespaces).lowercased() == normalized {
                parts[i].unitPrice = newPrice
            }
        }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(parts) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([CustomPart].self, from: data) {
            parts = decoded
        }
    }
}

struct WoodPriceSet: Codable {
    var pinePicket6: Double = 0
    var cedarPicket6: Double = 0
    var pinePicket8: Double = 0
    var cedarPicket8: Double = 0
    var pineRail: Double = 0
    var cedarRail8: Double = 0
    var cedarRail10: Double = 0
    var post4x4x8: Double = 0
    var post5x5x8: Double = 0
    var post4x4x12: Double = 0
    var post6x6x12: Double = 0
    var concrete80lb: Double = 0
    var nail175: Double = 0
    var nail3: Double = 0
    var hingeSet: Double = 0
    var latch: Double = 0
    var dropRod: Double = 0
    var singleGateSwingIn: Double = 0
    var singleGateSwingOut: Double = 0
    var doubleGateSwingIn: Double = 0
    var doubleGateSwingOut: Double = 0
    var lagScrew: Double = 0
    var cedarCap2x6x16: Double = 0
    var cedarTrim1x4: Double = 0
    var deckScrewsPerLb: Double = 0
    var laborMinimum: Double = 0
}
