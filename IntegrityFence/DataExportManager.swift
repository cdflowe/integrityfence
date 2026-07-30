import Foundation
import SwiftUI

enum DataExportManager {

    struct AppDataExport: Codable {
        let exportDate: Date
        let appVersion: String
        let leads: [Lead]?
        let bids: [SavedBid]?
        let customers: [CustomerProfile]?
        let receipts: [Receipt]?
        let woodPrices: WoodPriceSet
        let settings: ExportedSettings
    }

    struct ExportedSettings: Codable {
        let taxRate: Double
        let defaultMarginPercent: Double
        let baseProfitMargin: Double
        let removalRatePerFoot: Double
        let companyName: String
        let companyTagline: String
    }

    // MARK: - Import Result

    struct ImportResult {
        var leadsImported: Int = 0
        var bidsImported: Int = 0
        var customersImported: Int = 0
        var receiptsImported: Int = 0
        var settingsRestored: Bool = false
        var pricesRestored: Bool = false
        var exportDate: Date?

        var summary: String {
            var parts: [String] = []
            if leadsImported > 0 { parts.append("\(leadsImported) lead\(leadsImported == 1 ? "" : "s")") }
            if bidsImported > 0 { parts.append("\(bidsImported) bid\(bidsImported == 1 ? "" : "s")") }
            if customersImported > 0 { parts.append("\(customersImported) customer\(customersImported == 1 ? "" : "s")") }
            if receiptsImported > 0 { parts.append("\(receiptsImported) receipt\(receiptsImported == 1 ? "" : "s")") }
            if settingsRestored { parts.append("settings") }
            if pricesRestored { parts.append("wood prices") }
            if parts.isEmpty { return "No data found in file." }
            return "Imported: " + parts.joined(separator: ", ")
        }

        var totalItems: Int {
            leadsImported + bidsImported + customersImported + receiptsImported
        }
    }

    // MARK: - Export

    static func exportAll() -> URL? {
        let settings = AppSettings.shared
        let export = AppDataExport(
            exportDate: Date(),
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0",
            leads: LeadStore.shared.leads,
            bids: BidsStore.shared.bids,
            customers: CustomerStore.shared.customers,
            receipts: ReceiptStore.shared.receipts,
            woodPrices: PriceStore.shared.wood,
            settings: ExportedSettings(
                taxRate: settings.taxRate,
                defaultMarginPercent: settings.defaultMarginPercent,
                baseProfitMargin: settings.baseProfitMargin,
                removalRatePerFoot: settings.removalRatePerFoot,
                companyName: settings.companyName,
                companyTagline: settings.companyTagline
            )
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        guard let data = try? encoder.encode(export) else { return nil }

        let dateStr = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .none)
            .replacingOccurrences(of: "/", with: "-")
        let fileName = "IntegrityFence_Backup_\(dateStr).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)

        do {
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    // MARK: - Import

    /// Import data from an exported JSON backup file.
    /// Merges by ID — existing records are skipped, new ones are added.
    static func importAll(from url: URL) -> ImportResult? {
        guard url.startAccessingSecurityScopedResource() else {
            // Try without security scope (some file sources don't need it)
            return performImport(from: url)
        }
        defer { url.stopAccessingSecurityScopedResource() }
        return performImport(from: url)
    }

    private static func performImport(from url: URL) -> ImportResult? {
        guard let data = try? Data(contentsOf: url) else { return nil }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        guard let export = try? decoder.decode(AppDataExport.self, from: data) else {
            // Try with default date strategy as fallback
            let fallbackDecoder = JSONDecoder()
            guard let export = try? fallbackDecoder.decode(AppDataExport.self, from: data) else {
                return nil
            }
            return applyImport(export)
        }

        return applyImport(export)
    }

    private static func applyImport(_ export: AppDataExport) -> ImportResult {
        var result = ImportResult()
        result.exportDate = export.exportDate

        // --- Leads: merge by ID ---
        if let importedLeads = export.leads, !importedLeads.isEmpty {
            let existingIDs = Set(LeadStore.shared.leads.map(\.id))
            let newLeads = importedLeads.filter { !existingIDs.contains($0.id) }
            for lead in newLeads {
                LeadStore.shared.leads.append(lead)
            }
            if !newLeads.isEmpty {
                LeadStore.shared.saveWithoutSync()
                result.leadsImported = newLeads.count
            }
        }

        // --- Bids: merge by ID ---
        if let importedBids = export.bids, !importedBids.isEmpty {
            let existingIDs = Set(BidsStore.shared.bids.map(\.id))
            let newBids = importedBids.filter { !existingIDs.contains($0.id) }
            for bid in newBids {
                BidsStore.shared.bids.append(bid)
            }
            if !newBids.isEmpty {
                BidsStore.shared.forcePersist()
                result.bidsImported = newBids.count
            }
        }

        // --- Customers: merge by ID ---
        if let importedCustomers = export.customers, !importedCustomers.isEmpty {
            let existingIDs = Set(CustomerStore.shared.customers.map(\.id))
            let newCustomers = importedCustomers.filter { !existingIDs.contains($0.id) }
            for customer in newCustomers {
                CustomerStore.shared.customers.append(customer)
            }
            if !newCustomers.isEmpty {
                CustomerStore.shared.forceSave()
                result.customersImported = newCustomers.count
            }
        }

        // --- Receipts: merge by ID ---
        if let importedReceipts = export.receipts, !importedReceipts.isEmpty {
            let existingIDs = Set(ReceiptStore.shared.receipts.map(\.id))
            let newReceipts = importedReceipts.filter { !existingIDs.contains($0.id) }
            for receipt in newReceipts {
                ReceiptStore.shared.receipts.append(receipt)
            }
            if !newReceipts.isEmpty {
                ReceiptStore.shared.forcePersist()
                result.receiptsImported = newReceipts.count
            }
        }

        // --- Wood Prices ---
        let wp = export.woodPrices
        let hasAnyPrice = wp.pinePicket6 > 0 || wp.cedarPicket6 > 0 || wp.pineRail > 0 || wp.post4x4x8 > 0
        if hasAnyPrice {
            PriceStore.shared.wood = wp
            PriceStore.shared.saveWood()
            result.pricesRestored = true
        }

        // --- Settings ---
        let s = export.settings
        let appSettings = AppSettings.shared
        appSettings.taxRate = s.taxRate
        appSettings.defaultMarginPercent = s.defaultMarginPercent
        appSettings.baseProfitMargin = s.baseProfitMargin
        appSettings.removalRatePerFoot = s.removalRatePerFoot
        if !s.companyName.isEmpty { appSettings.companyName = s.companyName }
        if !s.companyTagline.isEmpty { appSettings.companyTagline = s.companyTagline }
        appSettings.save()
        result.settingsRestored = true

        return result
    }
}
