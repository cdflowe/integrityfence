import Foundation

enum WoodFenceCalculator {

    struct Inputs {
        var totalFootage: Double = 0
        var style: WoodFenceStyle = .cedarPrivacy6
        var corners: Int = 0
        var numberOfRuns: Int = 1
        var singleGates: Int = 0
        var doubleGates: Int = 0
        var singleGateSwing: GateSwing = .swingOut
        var doubleGateSwing: GateSwing = .swingOut
        var laborRateOverride: Double? = nil
        var removalFootage: Double = 0
    }

    private enum Prices {
        static let pinePicket6: Double = 0
        static let cedarPicket6: Double = 0
        static let pinePicket8: Double = 0
        static let cedarPicket8: Double = 0
        static let pineRail: Double = 0
        static let cedarRail8: Double = 0
        static let cedarRail10: Double = 0
        static let post4x4x8: Double = 0
        static let post5x5x8: Double = 0
        static let post4x4x12: Double = 0
        static let post6x6x12: Double = 0
        static let concrete80lb: Double = 0
        static let nail175: Double = 0
        static let nail3: Double = 0
        static let hingeSet: Double = 0
        static let latch: Double = 0
        static let dropRod: Double = 0
        static let lagScrew: Double = 0
        static let cedarCap2x6x16: Double = 0
        static let cedarTrim1x4: Double = 0
        static let deckScrewsPerLb: Double = 0
        static let laborMinimum: Double = 700.00
    }

    static func calculate(_ input: Inputs) -> EstimateSummary {
        guard input.totalFootage > 0 else {
            return EstimateSummary(fenceDescription: "", items: [], laborTotal: 0, removalFootage: 0)
        }

        let style = input.style
        let totalFootage = input.totalFootage
        let wp = PriceStore.shared.wood
        var items: [MaterialLineItem] = []

        // Gate footage is subtracted for fence structure (posts, sections, rails)
        // but INCLUDED for pickets (gates use pickets on them)
        let singleGateWidth: Double = 4.0
        let doubleGateWidth: Double = 10.0
        let gateFootage = Double(input.singleGates) * singleGateWidth + Double(input.doubleGates) * doubleGateWidth
        let fenceFootage = max(0, totalFootage - gateFootage)

        // Posts & sections based on FENCE footage (excluding gate openings)
        // Each separate run needs its own start + end post (+numberOfRuns instead of +1).
        // Corners where two runs share a post reduce the count by 1 each.
        let sections = Int(ceil(fenceFootage / style.sectionWidth))
        let linePosts = sections + max(1, input.numberOfRuns) - input.corners

        let postPrice: Double
        let postName: String
        if style.is8Foot {
            postPrice = wp.post4x4x12
            postName = "4x4x12 Post"
        } else {
            postPrice = wp.post4x4x8
            postName = "4x4x8 Post"
        }

        items.append(MaterialLineItem(category: "Posts", name: postName, quantity: Double(linePosts), unit: "ea", unitPrice: postPrice))

        // Concrete for line posts
        let bagsPerLinePost: Double = style.is8Foot ? 1.5 : 1.0
        var totalConcreteBags = ceil(Double(linePosts) * bagsPerLinePost)

        // Rails — ALWAYS use pine pricing for fence rails (gate frames use cedar)
        let railPrice = wp.pineRail
        let baseRails = sections * style.railsPerSection
        let railOverage = style.isHorizontal ? 0 : Int(ceil(Double(baseRails) * 0.05))
        let totalRails = baseRails + railOverage

        if !style.isHorizontal || style.railsPerSection > 0 {
            items.append(MaterialLineItem(category: "Rails", name: "Pine 2x4x8 Rail", quantity: Double(totalRails), unit: "ea", unitPrice: railPrice))
        }

        // Pickets — based on TOTAL footage (gates use pickets too)
        let picketPrice: Double
        let picketName: String
        var basePicketCount: Int
        let picketOverageRate: Double

        if style.isHorizontal {
            picketPrice = style.is8Foot ? wp.cedarPicket8 : wp.cedarPicket6
            let picketsPerSection = style == .horizontalCedar8 ? 19 : 15
            // For horizontal, pickets are per section — use fence sections + gate pickets
            let fenceSectionPickets = sections * picketsPerSection
            let gateSectionPickets = Int(ceil(gateFootage / style.sectionWidth)) * picketsPerSection
            basePicketCount = fenceSectionPickets + gateSectionPickets
            picketOverageRate = 0.0
            picketName = style.is8Foot ? "8' Cedar Picket" : "6' Cedar Picket"
        } else if style == .shadowbox {
            picketPrice = wp.cedarPicket6
            basePicketCount = Int(ceil(totalFootage * 3.2))
            picketOverageRate = 0.07
            picketName = "6' Cedar Picket"
        } else {
            let totalInches = totalFootage * 12.0
            basePicketCount = Int(ceil(totalInches / 5.5))
            picketOverageRate = 0.07

            if style.is8Foot {
                picketPrice = style.isCedar ? wp.cedarPicket8 : wp.pinePicket8
                picketName = style.isCedar ? "8' Cedar Picket" : "8' Pine Picket"
            } else {
                picketPrice = style.isCedar ? wp.cedarPicket6 : wp.pinePicket6
                picketName = style.isCedar ? "6' Cedar Picket" : "6' Pine Picket"
            }
        }

        var picketOverage = Int(ceil(Double(basePicketCount) * picketOverageRate))
        if style == .shadowbox {
            picketOverage = min(picketOverage, 20)
        }
        let totalPickets = basePicketCount + picketOverage

        items.append(MaterialLineItem(category: "Pickets", name: picketName, quantity: Double(totalPickets), unit: "ea", unitPrice: picketPrice))

        // Picket nails — based on TOTAL footage picket count (gates need nails too)
        let nailsPerPicket: Int
        if style.is8Foot && !style.isHorizontal {
            nailsPerPicket = 8
        } else if style.isHorizontal {
            nailsPerPicket = 2
        } else {
            nailsPerPicket = 6
        }

        let basePicketNails = basePicketCount * nailsPerPicket
        let picketNailOverage = Int(ceil(Double(basePicketNails) * 0.05))
        let totalPicketNails = basePicketNails + picketNailOverage

        items.append(MaterialLineItem(category: "Fasteners", name: "1-3/4\" Ring Shank Nails", quantity: Double(totalPicketNails), unit: "ea", unitPrice: wp.nail175))

        // Rail nails — based on FENCE sections only (no rails in gate openings)
        if !style.isHorizontal {
            let railNailsPerSection = style.railsPerSection * 4
            let baseRailNails = sections * railNailsPerSection
            let railNailOverage = Int(ceil(Double(baseRailNails) * 0.05))
            let totalRailNails = baseRailNails + railNailOverage
            items.append(MaterialLineItem(category: "Fasteners", name: "3\" Ring Shank Nails", quantity: Double(totalRailNails), unit: "ea", unitPrice: wp.nail3))
        }

        // Cap & Trim extras — based on fence footage (no cap/trim over gate openings)
        if style == .capAndTrim {
            let capBoards = Int(ceil(fenceFootage / 16.0))
            let trimBoards = Int(ceil(fenceFootage / 8.0))
            let screwPounds = Int(ceil(fenceFootage / 100.0))

            items.append(MaterialLineItem(category: "Cap & Trim", name: "Cedar 2x6x16 Cap Board", quantity: Double(capBoards), unit: "ea", unitPrice: wp.cedarCap2x6x16))
            items.append(MaterialLineItem(category: "Cap & Trim", name: "Cedar 1x4x8 Trim", quantity: Double(trimBoards), unit: "ea", unitPrice: wp.cedarTrim1x4))
            items.append(MaterialLineItem(category: "Cap & Trim", name: "3\" Deck Screws", quantity: Double(screwPounds), unit: "lb", unitPrice: wp.deckScrewsPerLb))
        }

        // Gates
        var gateLabor: Double = 0

        if input.singleGates > 0 {
            let n = Double(input.singleGates)
            let gatePostPrice = style.is8Foot ? wp.post6x6x12 : wp.post5x5x8
            let gateLatchPostPrice = style.is8Foot ? wp.post6x6x12 : wp.post4x4x8
            let gatePostName = style.is8Foot ? "6x6x12 Gate Post (Hinge)" : "5x5x8 Gate Post (Hinge)"
            let gateLatchName = style.is8Foot ? "6x6x12 Gate Post (Latch)" : "4x4x8 Gate Post (Latch)"

            items.append(MaterialLineItem(category: "Gates", name: "\(gatePostName) (\(input.singleGateSwing.shortLabel))", quantity: n, unit: "ea", unitPrice: gatePostPrice))
            items.append(MaterialLineItem(category: "Gates", name: gateLatchName, quantity: n, unit: "ea", unitPrice: gateLatchPostPrice))
            items.append(MaterialLineItem(category: "Gates", name: "Hinge Set", quantity: n, unit: "ea", unitPrice: wp.hingeSet))
            items.append(MaterialLineItem(category: "Gates", name: "Latch Kit", quantity: n, unit: "ea", unitPrice: wp.latch))
            items.append(MaterialLineItem(category: "Gates", name: "Cedar 2x4x8 Gate Frame", quantity: n * 4, unit: "ea", unitPrice: wp.cedarRail8))
            items.append(MaterialLineItem(category: "Gates", name: "Lag Screws", quantity: n * 6, unit: "ea", unitPrice: wp.lagScrew))
            let swingPrice = input.singleGateSwing == .swingIn ? wp.singleGateSwingIn : wp.singleGateSwingOut
            if swingPrice > 0 {
                items.append(MaterialLineItem(category: "Gates", name: "Single Gate \(input.singleGateSwing.label) Hardware", quantity: n, unit: "ea", unitPrice: swingPrice))
            }

            let hingeBags: Double = style.is8Foot ? 2.0 : 2.0
            let latchBags: Double = style.is8Foot ? 2.0 : 1.0
            totalConcreteBags += n * (hingeBags + latchBags)
            gateLabor += n * 50.0
        }

        if input.doubleGates > 0 {
            let n = Double(input.doubleGates)
            let gatePostPrice = style.is8Foot ? wp.post6x6x12 : wp.post5x5x8
            let gatePostName = style.is8Foot ? "6x6x12 Gate Post" : "5x5x8 Gate Post"

            items.append(MaterialLineItem(category: "Gates", name: "\(gatePostName) (DD, \(input.doubleGateSwing.shortLabel))", quantity: n * 2, unit: "ea", unitPrice: gatePostPrice))
            items.append(MaterialLineItem(category: "Gates", name: "Hinge Set (DD)", quantity: n * 2, unit: "ea", unitPrice: wp.hingeSet))
            items.append(MaterialLineItem(category: "Gates", name: "Latch Kit (DD)", quantity: n, unit: "ea", unitPrice: wp.latch))
            items.append(MaterialLineItem(category: "Gates", name: "Drop Rod", quantity: n, unit: "ea", unitPrice: wp.dropRod))
            items.append(MaterialLineItem(category: "Gates", name: "Cedar 2x4x8 Gate Frame (DD)", quantity: n * 8, unit: "ea", unitPrice: wp.cedarRail8))
            items.append(MaterialLineItem(category: "Gates", name: "Cedar 2x4x10 Gate Frame (DD)", quantity: n * 2, unit: "ea", unitPrice: wp.cedarRail10))
            items.append(MaterialLineItem(category: "Gates", name: "Lag Screws (DD)", quantity: n * 12, unit: "ea", unitPrice: wp.lagScrew))
            let swingPrice = input.doubleGateSwing == .swingIn ? wp.doubleGateSwingIn : wp.doubleGateSwingOut
            if swingPrice > 0 {
                items.append(MaterialLineItem(category: "Gates", name: "Double Gate \(input.doubleGateSwing.label) Hardware", quantity: n, unit: "ea", unitPrice: swingPrice))
            }

            let bagsPerPost: Double = style.is8Foot ? 2.0 : 2.0
            totalConcreteBags += n * 2 * bagsPerPost
            gateLabor += n * 100.0
        }

        items.append(MaterialLineItem(category: "Concrete", name: "Concrete 80 lb bag", quantity: totalConcreteBags, unit: "bag", unitPrice: wp.concrete80lb))

        // Custom parts — based on fence footage
        let customParts = CustomPartStore.shared.woodParts
        for part in customParts where part.unitPrice > 0 {
            let qty: Double
            switch part.perUnit {
            case "perFoot":
                qty = ceil(fenceFootage * part.qtyPerUnit)
            case "perPost":
                qty = Double(linePosts) * part.qtyPerUnit
            case "perSection":
                qty = Double(sections) * part.qtyPerUnit
            default: // perJob
                qty = part.qtyPerUnit
            }
            if qty > 0 {
                items.append(MaterialLineItem(category: part.section, name: part.name, quantity: qty, unit: part.unit, unitPrice: part.unitPrice))
            }
        }

        // Labor — based on total footage (fence + gates)
        let laborRate = input.laborRateOverride ?? style.laborRatePerFoot
        var buildLabor = totalFootage * laborRate + gateLabor
        if buildLabor < wp.laborMinimum {
            buildLabor = wp.laborMinimum
        }

        let desc = "\(style.rawValue) — \(Int(totalFootage)) ft"

        return EstimateSummary(
            fenceDescription: desc,
            items: items.filter { $0.quantity > 0 },
            laborTotal: buildLabor,
            removalFootage: input.removalFootage
        )
    }
}
