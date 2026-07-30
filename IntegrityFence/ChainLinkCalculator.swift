import Foundation

enum ChainLinkCalculator {

    struct Inputs {
        var totalFootage: Double = 0
        var height: FenceHeight = .four
        var color: ChainLinkColor = .galvanized
        var endPosts: Int = 2
        var corners: Int = 0
        var walkGates: Int = 0
        var doubleDriveGates: Int = 0
        var walkGateSwing: GateSwing = .swingOut
        var ddGateSwing: GateSwing = .swingOut
        var laborRatePerFoot: Double = 4.00
        var removalFootage: Double = 0
    }

    struct Pricing {
        let meshPerRoll: Double
        let topRailPerStick: Double
        let terminalPost: Double
        let linePost: Double
        let tensionBar: Double
        let railEnd: Double
        let tensionBand: Double
        let braceBand: Double
        let domeCap: Double
        let loopCap: Double
        let walkGate: Double
        let ddGate: Double
        let walkGateHardware: Double
        let ddGateHardware: Double
        let dropRod: Double
        let walkGateSwingIn: Double
        let walkGateSwingOut: Double
        let ddGateSwingIn: Double
        let ddGateSwingOut: Double
        let carriageBolt: Double
        let tieWire: Double
        let tensionWire: Double
        let hogRings: Double
    }

    static func pricing(height: FenceHeight, color: ChainLinkColor) -> Pricing {
        Pricing(
            meshPerRoll: 0, topRailPerStick: 0,
            terminalPost: 0, linePost: 0,
            tensionBar: 0, railEnd: 0,
            tensionBand: 0, braceBand: 0,
            domeCap: 0, loopCap: 0,
            walkGate: 0, ddGate: 0,
            walkGateHardware: 0, ddGateHardware: 0,
            dropRod: 0,
            walkGateSwingIn: 0, walkGateSwingOut: 0,
            ddGateSwingIn: 0, ddGateSwingOut: 0,
            carriageBolt: 0,
            tieWire: 0, tensionWire: 0, hogRings: 0
        )
    }

    static func calculate(_ input: Inputs) -> EstimateSummary {
        guard input.totalFootage > 0 else {
            return EstimateSummary(fenceDescription: "", items: [], laborTotal: 0, removalFootage: 0)
        }

        let stored = PriceStore.shared.chainLinkPrices(height: input.height, color: input.color)
        let p = stored.toPricing()
        let h = input.height.tensionBandsPerRun

        // Gate footage subtracted for fence structure (mesh, rail, line posts)
        // Walk gates ~4ft, double drive gates ~10ft
        let walkGateWidth: Double = 4.0
        let ddGateWidth: Double = 10.0
        let gateFootage = Double(input.walkGates) * walkGateWidth + Double(input.doubleDriveGates) * ddGateWidth
        let fenceFootage = max(0, input.totalFootage - gateFootage)

        let totalGates = input.walkGates + input.doubleDriveGates
        let gatePosts = (input.walkGates + input.doubleDriveGates) * 2

        let totalTerminalPosts = input.endPosts + input.corners + gatePosts
        let runs = max(1, (input.endPosts + 2 * input.corners + 2 * totalGates) / 2)
        // Sections based on FENCE footage (excluding gate openings)
        let totalSections = Int(ceil(fenceFootage / 10.0))
        let totalLinePosts = max(0, totalSections - runs)
        let totalPosts = totalTerminalPosts + totalLinePosts

        // Terminal post hardware
        let endPostRuns = input.endPosts
        let cornerRuns = input.corners * 2
        let gatePostRuns = gatePosts
        let totalRunConnections = endPostRuns + cornerRuns + gatePostRuns

        let domeCaps = totalTerminalPosts
        let braceBands = input.endPosts * 2 + input.corners * 4 + gatePosts * 2
        let railEnds = input.endPosts * 1 + input.corners * 2 + gatePosts * 1
        let tensionBands = totalRunConnections * h

        // Tension bars at termination points (ends + gate posts)
        let tensionBars = input.endPosts + gatePosts

        // Line post hardware
        let loopCaps = totalLinePosts
        let linePostTies = totalLinePosts * h

        // Top rail & mesh — fence footage only (not gate openings)
        let topRailSticks = Int(ceil(fenceFootage / 21.0))
        let topRailTies = totalSections * 5
        let meshRolls = Int(ceil(fenceFootage / 50.0))

        // Fasteners
        let carriageBolts = tensionBands + braceBands
        let totalTies = linePostTies + topRailTies
        let tensionWireRolls = max(1, Int(ceil(fenceFootage / 500.0)))
        let hogRingBags = 1

        // Concrete
        let concreteLbs = totalPosts * 60
        let concreteBags = Int(ceil(Double(concreteLbs) / 80.0))

        var items: [MaterialLineItem] = []

        items.append(MaterialLineItem(category: "Mesh", name: "\(input.height.label) \(input.color.rawValue) Chain Link (50' roll)", quantity: Double(meshRolls), unit: "roll", unitPrice: p.meshPerRoll))
        items.append(MaterialLineItem(category: "Rail", name: "Top Rail 21' \(input.color.rawValue)", quantity: Double(topRailSticks), unit: "ea", unitPrice: p.topRailPerStick))
        items.append(MaterialLineItem(category: "Posts", name: "Terminal Post 2-3/8\" \(input.color.rawValue)", quantity: Double(totalTerminalPosts), unit: "ea", unitPrice: p.terminalPost))
        items.append(MaterialLineItem(category: "Posts", name: "Line Post 1-5/8\" \(input.color.rawValue)", quantity: Double(totalLinePosts), unit: "ea", unitPrice: p.linePost))

        items.append(MaterialLineItem(category: "Hardware", name: "Tension Bars", quantity: Double(tensionBars), unit: "ea", unitPrice: p.tensionBar))
        items.append(MaterialLineItem(category: "Hardware", name: "Tension Bands", quantity: Double(tensionBands), unit: "ea", unitPrice: p.tensionBand))
        items.append(MaterialLineItem(category: "Hardware", name: "Brace Bands", quantity: Double(braceBands), unit: "ea", unitPrice: p.braceBand))
        items.append(MaterialLineItem(category: "Hardware", name: "Rail Ends", quantity: Double(railEnds), unit: "ea", unitPrice: p.railEnd))
        items.append(MaterialLineItem(category: "Hardware", name: "Dome Caps (Terminal)", quantity: Double(domeCaps), unit: "ea", unitPrice: p.domeCap))
        items.append(MaterialLineItem(category: "Hardware", name: "Loop Caps (Line)", quantity: Double(loopCaps), unit: "ea", unitPrice: p.loopCap))

        if input.walkGates > 0 {
            items.append(MaterialLineItem(category: "Gates", name: "Walk Gate \(input.height.label) (\(input.walkGateSwing.shortLabel))", quantity: Double(input.walkGates), unit: "ea", unitPrice: p.walkGate))
            items.append(MaterialLineItem(category: "Gates", name: "Walk Gate Hardware Set", quantity: Double(input.walkGates), unit: "ea", unitPrice: p.walkGateHardware))
            let swingPrice = input.walkGateSwing == .swingIn ? p.walkGateSwingIn : p.walkGateSwingOut
            if swingPrice > 0 {
                items.append(MaterialLineItem(category: "Gates", name: "Walk Gate \(input.walkGateSwing.label) Hardware", quantity: Double(input.walkGates), unit: "ea", unitPrice: swingPrice))
            }
        }
        if input.doubleDriveGates > 0 {
            items.append(MaterialLineItem(category: "Gates", name: "DD Gate 10' x \(input.height.label) (\(input.ddGateSwing.shortLabel))", quantity: Double(input.doubleDriveGates), unit: "ea", unitPrice: p.ddGate))
            items.append(MaterialLineItem(category: "Gates", name: "DD Gate Hardware Set", quantity: Double(input.doubleDriveGates), unit: "ea", unitPrice: p.ddGateHardware))
            items.append(MaterialLineItem(category: "Gates", name: "Drop Rods", quantity: Double(input.doubleDriveGates), unit: "ea", unitPrice: p.dropRod))
            let swingPrice = input.ddGateSwing == .swingIn ? p.ddGateSwingIn : p.ddGateSwingOut
            if swingPrice > 0 {
                items.append(MaterialLineItem(category: "Gates", name: "DD Gate \(input.ddGateSwing.label) Hardware", quantity: Double(input.doubleDriveGates), unit: "ea", unitPrice: swingPrice))
            }
        }

        items.append(MaterialLineItem(category: "Fasteners", name: "Carriage Bolts 5/16\"", quantity: Double(carriageBolts), unit: "ea", unitPrice: p.carriageBolt))
        items.append(MaterialLineItem(category: "Fasteners", name: "Tie Wire", quantity: Double(totalTies), unit: "ea", unitPrice: p.tieWire))
        items.append(MaterialLineItem(category: "Fasteners", name: "Tension Wire (500')", quantity: Double(tensionWireRolls), unit: "roll", unitPrice: p.tensionWire))
        items.append(MaterialLineItem(category: "Fasteners", name: "Hog Rings (500/bag)", quantity: Double(hogRingBags), unit: "bag", unitPrice: p.hogRings))

        items.append(MaterialLineItem(category: "Concrete", name: "Concrete 80 lb bag", quantity: Double(concreteBags), unit: "bag", unitPrice: 6.50))

        // Custom parts — based on fence footage
        let customParts = CustomPartStore.shared.chainLinkParts
        for part in customParts where part.unitPrice > 0 {
            let qty: Double
            switch part.perUnit {
            case "perFoot":
                qty = ceil(fenceFootage * part.qtyPerUnit)
            case "perPost":
                qty = Double(totalPosts) * part.qtyPerUnit
            case "perSection":
                qty = Double(totalSections) * part.qtyPerUnit
            default: // perJob
                qty = part.qtyPerUnit
            }
            if qty > 0 {
                items.append(MaterialLineItem(category: part.section, name: part.name, quantity: qty, unit: part.unit, unitPrice: part.unitPrice))
            }
        }

        var laborTotal = input.totalFootage * input.laborRatePerFoot
        if laborTotal < 700.0 {
            laborTotal = 700.0
        }
        let desc = "\(input.height.label) \(input.color.rawValue) Chain Link — \(Int(input.totalFootage)) ft"

        return EstimateSummary(
            fenceDescription: desc,
            items: items.filter { $0.quantity > 0 },
            laborTotal: laborTotal,
            removalFootage: input.removalFootage
        )
    }
}
