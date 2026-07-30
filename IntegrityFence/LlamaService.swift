import Foundation

/// Smart description generator for fence estimates.
/// Uses intelligent templates built from estimate data to produce professional job descriptions.
/// The Qwen3-0.6B GGUF model has been downloaded to ~/Documents/IntegrityFenceCalc/models/
/// and can be integrated for AI-enhanced descriptions when llama.cpp SPM support is added.
@Observable
final class LlamaService: @unchecked Sendable {
    static let shared = LlamaService()

    var isLoaded = false
    var isGenerating = false

    private init() {}

    func loadModel() {
        // Model file is available at:
        // ~/Documents/IntegrityFenceCalc/models/.../Qwen3-0.6B-Q4_0.gguf
        // Once llama.cpp Swift package is added via Xcode, this will load the model for AI inference.
        isLoaded = false
    }

    // MARK: - Description generation

    func generateDescription(for estimate: EstimateSummary, sections: [FenceSection]) async -> String {
        isGenerating = true
        defer { isGenerating = false }

        // Simulate brief processing time for natural UX
        try? await Task.sleep(nanoseconds: 400_000_000)

        return buildDescription(for: estimate, sections: sections)
    }

    private func buildDescription(for estimate: EstimateSummary, sections: [FenceSection]) -> String {
        var parts: [String] = []

        // Opening — what we're installing
        let totalFt = sections.reduce(0.0) { $0 + $1.footage }
        let fenceType = estimate.fenceDescription

        if totalFt > 0 {
            parts.append("\(CompanyInfo.fullName) will furnish and install \(Int(totalFt)) linear feet of \(fenceType).")
        } else {
            parts.append("\(CompanyInfo.fullName) will furnish and install \(fenceType).")
        }

        // Section details
        if sections.count > 1 {
            var sectionDesc = "The project consists of \(sections.count) sections: "
            let details = sections.map { section -> String in
                var s = "\(section.label) at \(Int(section.footage))'"
                if section.hasGate {
                    s += " with \(section.gateType.lowercased()) gate"
                }
                return s
            }
            sectionDesc += details.joined(separator: ", ") + "."
            parts.append(sectionDesc)
        } else if sections.count == 1, sections[0].hasGate {
            parts.append("Installation includes a \(sections[0].gateType.lowercased()) gate.")
        }

        // Gate summary if multiple
        let gatedSections = sections.filter { $0.hasGate }
        if gatedSections.count > 1 {
            let walkGates = gatedSections.filter { $0.gateType == "Walk" }.count
            let doubleGates = gatedSections.filter { $0.gateType == "Double" || $0.gateType == "Double Drive" }.count
            var gateParts: [String] = []
            if walkGates > 0 { gateParts.append("\(walkGates) walk gate\(walkGates == 1 ? "" : "s")") }
            if doubleGates > 0 { gateParts.append("\(doubleGates) double drive gate\(doubleGates == 1 ? "" : "s")") }
            parts.append("Total gates: \(gateParts.joined(separator: " and ")).")
        }

        // Removal
        if estimate.removalFootage > 0 {
            parts.append("Scope includes removal and disposal of approximately \(Int(estimate.removalFootage)) linear feet of existing fence.")
        }

        // Location
        if !estimate.jobAddress.isEmpty {
            parts.append("Work to be performed at \(estimate.jobAddress).")
        }

        // Standard inclusions
        parts.append("All materials, labor, hardware, and necessary concrete are included in this estimate.")

        // Terms
        parts.append("Work to be completed in a timely manner, subject to weather conditions and material availability. \(CompanyInfo.name) will call 811 for utility locates prior to installation. Customer is responsible for verifying property lines.")

        return parts.joined(separator: " ")
    }
}
