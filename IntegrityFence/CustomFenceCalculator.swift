import Foundation

// MARK: - Generic Calculator for Custom Fence Types

enum CustomFenceCalculator {

    struct Inputs {
        var totalFootage: Double = 0
        var fenceType: CustomFenceType
        var corners: Int = 0
        var numberOfRuns: Int = 1
        var walkGates: Int = 0
        var doubleGates: Int = 0
        var removalFootage: Double = 0
    }

    static func calculate(_ input: Inputs) -> EstimateSummary {
        guard input.totalFootage > 0 else {
            return EstimateSummary(fenceDescription: "", items: [], laborTotal: 0, removalFootage: 0)
        }

        let ft = input.fenceType
        let totalFootage = input.totalFootage
        var items: [MaterialLineItem] = []

        // Gate footage subtracted for fence structure
        let gateFootage = Double(input.walkGates) * 4.0 + Double(input.doubleGates) * 10.0
        let fenceFootage = max(0, totalFootage - gateFootage)

        // Posts & Sections — based on fence footage
        let sections = Int(ceil(fenceFootage / ft.sectionWidth))
        let posts = sections + max(1, input.numberOfRuns) - input.corners

        if ft.postPrice > 0 {
            items.append(MaterialLineItem(
                category: "Posts",
                name: ft.postPartID.isEmpty ? "\(ft.category) Post" : partName(ft.postPartID, fallback: "\(ft.category) Post"),
                quantity: Double(posts),
                unit: "ea",
                unitPrice: ft.postPrice
            ))
        }

        // Post caps
        if ft.postCapPrice > 0 {
            items.append(MaterialLineItem(
                category: "Caps",
                name: partName(ft.postCapPartID, fallback: "\(ft.category) Post Cap"),
                quantity: Double(posts),
                unit: "ea",
                unitPrice: ft.postCapPrice
            ))
        }

        // Rails — fence footage only
        if ft.railsPerSection > 0 && ft.railPrice > 0 {
            let baseRails = sections * ft.railsPerSection
            let overage = Int(ceil(Double(baseRails) * ft.overageRails))
            let totalRails = baseRails + overage
            items.append(MaterialLineItem(
                category: "Rails",
                name: partName(ft.railPartID, fallback: "\(ft.category) Rail"),
                quantity: Double(totalRails),
                unit: "ea",
                unitPrice: ft.railPrice
            ))
        }

        // Brackets (for panel systems — 1 set per section connection point)
        if ft.bracketPrice > 0 {
            let bracketSets = sections + 1  // each post needs bracket sets
            items.append(MaterialLineItem(
                category: "Brackets",
                name: partName(ft.bracketPartID, fallback: "\(ft.category) Bracket Set"),
                quantity: Double(bracketSets),
                unit: "set",
                unitPrice: ft.bracketPrice
            ))
        }

        // Pickets / Panels
        if ft.picketPrice > 0 {
            let picketCount: Int
            switch ft.picketStyle {
            case .panel:
                // Panel systems: 1 panel per section, includes gate sections for coverage
                let fencePanels = sections
                let gatePanels = 0  // gates are separate units
                picketCount = fencePanels + gatePanels
            case .individual:
                // Individual pickets on full footage (gates need pickets too)
                let totalInches = totalFootage * 12.0
                let base = Int(ceil(totalInches / 5.5))
                let overage = Int(ceil(Double(base) * ft.overagePickets))
                picketCount = base + overage
            case .horizontal:
                let base = sections * ft.picketsPerSection
                picketCount = base
            }

            items.append(MaterialLineItem(
                category: ft.picketStyle == .panel ? "Panels" : "Pickets",
                name: partName(ft.picketPartID, fallback: "\(ft.heightFeet)' \(ft.category) \(ft.picketStyle == .panel ? "Panel" : "Picket")"),
                quantity: Double(picketCount),
                unit: "ea",
                unitPrice: ft.picketPrice
            ))
        }

        // Concrete
        let concrete = PriceStore.shared.wood.concrete80lb
        if concrete > 0 {
            let gatePostConcrete = Double(input.walkGates) * 3.0 + Double(input.doubleGates) * 4.0
            let totalConcrete = ceil(Double(posts) * ft.concretePerPost) + gatePostConcrete
            items.append(MaterialLineItem(
                category: "Concrete",
                name: "Concrete 80 lb bag",
                quantity: totalConcrete,
                unit: "bag",
                unitPrice: concrete
            ))
        }

        // Gates
        var gateLabor: Double = 0

        if input.walkGates > 0 {
            let n = Double(input.walkGates)
            if ft.walkGatePrice > 0 {
                items.append(MaterialLineItem(
                    category: "Gates",
                    name: partName(ft.walkGatePartID, fallback: "\(ft.category) Walk Gate"),
                    quantity: n, unit: "ea", unitPrice: ft.walkGatePrice
                ))
            }
            if ft.gateHingePrice > 0 {
                items.append(MaterialLineItem(
                    category: "Gates",
                    name: partName(ft.gateHingePartID, fallback: "\(ft.category) Gate Hinge Set"),
                    quantity: n, unit: "set", unitPrice: ft.gateHingePrice
                ))
            }
            if ft.gateLatchPrice > 0 {
                items.append(MaterialLineItem(
                    category: "Gates",
                    name: partName(ft.gateLatchPartID, fallback: "\(ft.category) Gate Latch"),
                    quantity: n, unit: "ea", unitPrice: ft.gateLatchPrice
                ))
            }
            gateLabor += n * 50.0
        }

        if input.doubleGates > 0 {
            let n = Double(input.doubleGates)
            if ft.doubleGatePrice > 0 {
                items.append(MaterialLineItem(
                    category: "Gates",
                    name: partName(ft.doubleGatePartID, fallback: "\(ft.category) Double Gate"),
                    quantity: n, unit: "ea", unitPrice: ft.doubleGatePrice
                ))
            }
            if ft.gateHingePrice > 0 {
                items.append(MaterialLineItem(
                    category: "Gates",
                    name: partName(ft.gateHingePartID, fallback: "\(ft.category) Gate Hinge Set"),
                    quantity: n * 2, unit: "set", unitPrice: ft.gateHingePrice
                ))
            }
            if ft.gateLatchPrice > 0 {
                items.append(MaterialLineItem(
                    category: "Gates",
                    name: partName(ft.gateLatchPartID, fallback: "\(ft.category) Gate Latch"),
                    quantity: n, unit: "ea", unitPrice: ft.gateLatchPrice
                ))
            }
            gateLabor += n * 100.0
        }

        // Labor
        var labor = totalFootage * ft.laborRatePerFoot + gateLabor
        if labor < PriceStore.shared.wood.laborMinimum {
            labor = PriceStore.shared.wood.laborMinimum
        }

        let desc = "\(ft.displayName) — \(Int(totalFootage)) ft"

        return EstimateSummary(
            fenceDescription: desc,
            items: items.filter { $0.quantity > 0 },
            laborTotal: labor,
            removalFootage: input.removalFootage
        )
    }

    // Helper to get a readable name from a part ID
    private static func partName(_ partID: String, fallback: String) -> String {
        guard !partID.isEmpty else { return fallback }
        // Try to find the name from the part ID prefix
        let knownParts: [String: String] = [
            "VL-001": "Vinyl Line Post 5x5x8", "VL-002": "Vinyl End/Gate Post 5x5x8",
            "VL-003": "Vinyl Corner Post 5x5x8", "VL-004": "Vinyl Top Rail",
            "VL-005": "Vinyl Bottom Rail", "VL-006": "6' Vinyl Privacy Panel",
            "VL-007": "4' Vinyl Picket Panel", "VL-008": "Vinyl Post Cap",
            "VL-009": "Vinyl Walk Gate (4'W)", "VL-010": "Vinyl Double Gate (10'W)",
            "VL-011": "Vinyl Gate Hinge Set", "VL-012": "Vinyl Gate Latch",
            "VL-014": "Vinyl Rail Bracket Set",
            "CP-001": "Composite Post 4x4x8", "CP-002": "Composite Post Sleeve",
            "CP-003": "6' Composite Privacy Panel", "CP-004": "6' Composite Semi-Privacy Panel",
            "CP-005": "Composite Top Rail", "CP-006": "Composite Bottom Rail",
            "CP-007": "Composite Post Cap", "CP-008": "Composite Walk Gate",
            "CP-009": "Composite Gate Hinge Set", "CP-010": "Composite Gate Latch",
            "CP-011": "Composite Panel Bracket Set",
            "AL-001": "Aluminum Line Post", "AL-002": "Aluminum End Post",
            "AL-003": "Aluminum Corner Post",
            "AL-004": "4' Aluminum Panel (6' section)", "AL-005": "5' Aluminum Panel (6' section)",
            "AL-006": "6' Aluminum Panel (6' section)", "AL-007": "Aluminum Post Cap",
            "AL-008": "Aluminum Walk Gate (4'W)", "AL-009": "Aluminum Double Gate (10'W)",
            "AL-010": "Aluminum Gate Hinge Set", "AL-011": "Aluminum Gate Latch",
            "AL-012": "Aluminum Panel Bracket Set",
        ]
        return knownParts[partID] ?? fallback
    }
}
