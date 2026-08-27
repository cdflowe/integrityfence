import Foundation

enum WireFenceCalculator {

    struct Inputs {
        var totalFootage: Double = 0
        var rollLength: Double = 330
        var costPerRoll: Double = 0
        var laborRateOverride: Double? = nil
        var removalFootage: Double = 0
    }

    static func calculate(_ input: Inputs) -> EstimateSummary {
        guard input.totalFootage > 0 else {
            return EstimateSummary(fenceDescription: "", items: [], laborTotal: 0, removalFootage: 0)
        }

        var items: [MaterialLineItem] = []

        let rollsNeeded = Int(ceil(input.totalFootage / input.rollLength))

        if input.costPerRoll > 0 {
            items.append(MaterialLineItem(
                category: "Wire",
                name: "Wire Fence Roll (\(Int(input.rollLength)) ft)",
                quantity: Double(rollsNeeded),
                unit: "roll",
                unitPrice: input.costPerRoll
            ))
        }

        let laborRate = input.laborRateOverride ?? 2.00
        var labor = input.totalFootage * laborRate
        if labor < PriceStore.shared.wood.laborMinimum {
            labor = PriceStore.shared.wood.laborMinimum
        }

        let desc = "Wire Fence — \(Int(input.totalFootage)) ft"

        return EstimateSummary(
            fenceDescription: desc,
            items: items.filter { $0.quantity > 0 },
            laborTotal: labor,
            removalFootage: input.removalFootage
        )
    }
}
