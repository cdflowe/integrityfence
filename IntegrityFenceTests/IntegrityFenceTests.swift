import XCTest
@testable import IntegrityFence

final class IntegrityFenceTests: XCTestCase {

    // MARK: - AppSettings

    func testAppSettingsDefaults() {
        let settings = AppSettings()
        XCTAssertEqual(settings.taxRate, 9.75)
        XCTAssertEqual(settings.defaultMarginPercent, 30.0)
        XCTAssertEqual(settings.defaultChainLinkLaborRate, 4.00)
        XCTAssertEqual(settings.removalRatePerFoot, 3.00)
        XCTAssertEqual(settings.removalCrewRate, 2.00)
        XCTAssertEqual(settings.removalMarginRate, 1.00)
        XCTAssertEqual(settings.disposalCostPerLoad, 150.00)
        XCTAssertEqual(settings.feetPerDisposalLoad, 200.0)
    }

    func testAppSettingsBaseProfitMarginDefault() {
        let settings = AppSettings()
        XCTAssertEqual(settings.baseProfitMargin, 20.0)
    }

    // MARK: - EstimateSummary

    func testEstimateSummaryMaterialSubtotal() {
        let items = [
            MaterialLineItem(category: "Posts", name: "Post", quantity: 10, unit: "ea", unitPrice: 5.00),
            MaterialLineItem(category: "Rails", name: "Rail", quantity: 5, unit: "ea", unitPrice: 10.00),
        ]
        let summary = EstimateSummary(
            fenceDescription: "Test", items: items, laborTotal: 100, removalFootage: 0
        )
        XCTAssertEqual(summary.materialSubtotal, 100.0)
    }

    func testEstimateSummarySalesTax() {
        let items = [
            MaterialLineItem(category: "Posts", name: "Post", quantity: 10, unit: "ea", unitPrice: 10.00),
        ]
        let summary = EstimateSummary(
            fenceDescription: "Test", items: items, laborTotal: 0, removalFootage: 0
        )
        let expectedTax = (100.0 * summary.taxRate * 100).rounded() / 100
        XCTAssertEqual(summary.salesTax, expectedTax, accuracy: 0.01)
    }

    func testEstimateSummaryMaterialTotal() {
        let items = [
            MaterialLineItem(category: "Posts", name: "Post", quantity: 10, unit: "ea", unitPrice: 10.00),
        ]
        let summary = EstimateSummary(
            fenceDescription: "Test", items: items, laborTotal: 0, removalFootage: 0
        )
        XCTAssertEqual(summary.materialTotal, summary.materialSubtotal + summary.salesTax, accuracy: 0.01)
    }

    func testEstimateSummaryRemovalCosts() {
        let summary = EstimateSummary(
            fenceDescription: "Test", items: [], laborTotal: 0, removalFootage: 100
        )
        XCTAssertEqual(summary.removalTotal, 100 * AppSettings.shared.removalRatePerFoot, accuracy: 0.01)
        XCTAssertEqual(summary.removalCrewPay, 100 * AppSettings.shared.removalCrewRate, accuracy: 0.01)
        XCTAssertEqual(summary.removalMargin, 100 * AppSettings.shared.removalMarginRate, accuracy: 0.01)
    }

    func testEstimateSummaryDisposalCalculation() {
        let summary = EstimateSummary(
            fenceDescription: "Test", items: [], laborTotal: 0, removalFootage: 500
        )
        let expectedLoads = Int(ceil(500.0 / AppSettings.shared.feetPerDisposalLoad))
        XCTAssertEqual(summary.disposalLoads, expectedLoads)
        XCTAssertEqual(summary.disposalCost, Double(expectedLoads) * AppSettings.shared.disposalCostPerLoad, accuracy: 0.01)
    }

    func testEstimateSummaryZeroRemovalNoDisposal() {
        let summary = EstimateSummary(
            fenceDescription: "Test", items: [], laborTotal: 0, removalFootage: 0
        )
        XCTAssertEqual(summary.disposalLoads, 0)
        XCTAssertEqual(summary.disposalCost, 0)
    }

    func testEstimateSummaryGrandTotal() {
        let items = [
            MaterialLineItem(category: "Posts", name: "Post", quantity: 5, unit: "ea", unitPrice: 20.00),
        ]
        let summary = EstimateSummary(
            fenceDescription: "Test", items: items, laborTotal: 200, removalFootage: 50
        )
        let expected = summary.materialTotal + summary.laborTotal + summary.removalWithDisposal
        XCTAssertEqual(summary.grandTotal, expected, accuracy: 0.01)
    }

    // MARK: - MaterialLineItem

    func testMaterialLineItemExtendedPrice() {
        let item = MaterialLineItem(category: "Test", name: "Widget", quantity: 3, unit: "ea", unitPrice: 4.50)
        XCTAssertEqual(item.extendedPrice, 13.50, accuracy: 0.01)
    }

    func testMaterialLineItemExtendedPriceRounding() {
        let item = MaterialLineItem(category: "Test", name: "Widget", quantity: 3, unit: "ea", unitPrice: 1.333)
        XCTAssertEqual(item.extendedPrice, 4.0, accuracy: 0.01)
    }

    // MARK: - FenceSection

    func testFenceSectionProperties() {
        let section = FenceSection(label: "Front Yard", footage: 120, hasGate: true, gateType: "Walk")
        XCTAssertEqual(section.label, "Front Yard")
        XCTAssertEqual(section.footage, 120)
        XCTAssertTrue(section.hasGate)
        XCTAssertEqual(section.gateType, "Walk")
    }

    // MARK: - Enums

    func testFenceHeightCases() {
        let cases = FenceHeight.allCases
        XCTAssertEqual(cases.count, 3)
        XCTAssertEqual(FenceHeight.four.label, "4'")
        XCTAssertEqual(FenceHeight.five.label, "5'")
        XCTAssertEqual(FenceHeight.six.label, "6'")
    }

    func testFenceHeightTensionBands() {
        XCTAssertEqual(FenceHeight.four.tensionBandsPerRun, 3)
        XCTAssertEqual(FenceHeight.five.tensionBandsPerRun, 4)
        XCTAssertEqual(FenceHeight.six.tensionBandsPerRun, 5)
    }

    func testChainLinkColorCases() {
        let cases = ChainLinkColor.allCases
        XCTAssertEqual(cases.count, 2)
        XCTAssertEqual(ChainLinkColor.black.rawValue, "Black")
        XCTAssertEqual(ChainLinkColor.galvanized.rawValue, "Galvanized")
    }

    func testWoodFenceStyleCases() {
        let cases = WoodFenceStyle.allCases
        XCTAssertEqual(cases.count, 8)
    }

    func testWoodFenceStyleProperties() {
        XCTAssertTrue(WoodFenceStyle.cedarPrivacy6.isCedar)
        XCTAssertFalse(WoodFenceStyle.pinePrivacy6.isCedar)
        XCTAssertTrue(WoodFenceStyle.cedarPrivacy8.is8Foot)
        XCTAssertFalse(WoodFenceStyle.cedarPrivacy6.is8Foot)
        XCTAssertTrue(WoodFenceStyle.horizontalCedar6.isHorizontal)
        XCTAssertFalse(WoodFenceStyle.shadowbox.isHorizontal)
    }

    func testWoodFenceStyleLaborRates() {
        for style in WoodFenceStyle.allCases {
            XCTAssertGreaterThan(style.laborRatePerFoot, 0, "\(style.rawValue) should have a positive labor rate")
        }
    }

    func testWoodFenceStyleSectionWidth() {
        XCTAssertEqual(WoodFenceStyle.cedarPrivacy6.sectionWidth, 8.0)
        XCTAssertEqual(WoodFenceStyle.horizontalCedar6.sectionWidth, 6.0)
    }

    func testFenceCategoryCases() {
        let cases = FenceCategory.allCases
        XCTAssertEqual(cases.count, 2)
        XCTAssertEqual(FenceCategory.chainLink.rawValue, "Chain Link")
        XCTAssertEqual(FenceCategory.wood.rawValue, "Wood")
    }

    // MARK: - ChainLinkPriceSet

    func testChainLinkPriceSetDefaults() {
        let prices = ChainLinkPriceSet.defaults(height: .four, color: .galvanized)
        XCTAssertGreaterThanOrEqual(prices.meshPerRoll, 0)
    }

    func testChainLinkPriceSetToPricing() {
        let prices = ChainLinkPriceSet.defaults(height: .six, color: .black)
        let pricing = prices.toPricing()
        XCTAssertEqual(pricing.meshPerRoll, prices.meshPerRoll, accuracy: 0.001)
        XCTAssertEqual(pricing.topRailPerStick, prices.topRailPerStick, accuracy: 0.001)
        XCTAssertEqual(pricing.terminalPost, prices.terminalPost, accuracy: 0.001)
    }

    // MARK: - WoodPriceSet

    func testWoodPriceSetDefaults() {
        let wood = WoodPriceSet()
        // Wood prices now have real defaults (no longer zero)
        XCTAssertGreaterThanOrEqual(wood.pinePicket6, 0)
        XCTAssertGreaterThanOrEqual(wood.cedarPicket6, 0)
        XCTAssertGreaterThanOrEqual(wood.post4x4x8, 0)
        XCTAssertGreaterThanOrEqual(wood.concrete80lb, 0)
        XCTAssertGreaterThan(wood.laborMinimum, 0, "Labor minimum should be positive")
    }

    // MARK: - PriceStore

    func testPriceStoreAllPartsEmpty() {
        let store = PriceStore()
        let parts = store.allParts()
        XCTAssertTrue(parts.isEmpty || parts.allSatisfy { $0.price > 0 })
    }

    func testPriceStoreChainLinkRoundTrip() {
        let store = PriceStore()
        var prices = ChainLinkPriceSet.defaults(height: .four, color: .galvanized)
        prices.meshPerRoll = 99.99
        store.setChainLinkPrices(prices, height: .four, color: .galvanized)
        let retrieved = store.chainLinkPrices(height: .four, color: .galvanized)
        XCTAssertEqual(retrieved.meshPerRoll, 99.99, accuracy: 0.01)
    }

    // MARK: - UploadedDocument

    func testUploadedDocumentInit() {
        let doc = UploadedDocument(name: "Test", type: .priceList, detail: "Detail")
        XCTAssertEqual(doc.name, "Test")
        XCTAssertEqual(doc.type, .priceList)
        XCTAssertEqual(doc.detail, "Detail")
    }

    // MARK: - SavedBid

    func testSavedBidFromEstimate() {
        let items = [
            MaterialLineItem(category: "Posts", name: "Post", quantity: 5, unit: "ea", unitPrice: 10.00),
        ]
        let estimate = EstimateSummary(
            fenceDescription: "4' Chain Link - 100 ft", items: items, laborTotal: 400, removalFootage: 0,
            customerName: "Test Customer"
        )
        let bid = SavedBid(estimate: estimate, customerName: "Test Customer", category: "4' Chain Link")
        XCTAssertEqual(bid.customerName, "Test Customer")
        XCTAssertEqual(bid.category, "4' Chain Link")
        XCTAssertEqual(bid.materialTotal, estimate.materialTotal, accuracy: 0.01)
        XCTAssertEqual(bid.laborTotal, estimate.laborTotal, accuracy: 0.01)
        XCTAssertEqual(bid.grandTotal, estimate.grandTotal, accuracy: 0.01)
        XCTAssertEqual(bid.itemsSummary.count, 1)
    }

    // MARK: - FormFile

    func testFormFileSizeLabel() {
        let small = FormFile(url: URL(fileURLWithPath: "/tmp/test"), name: "test.pdf", date: Date(), size: 500)
        XCTAssertEqual(small.sizeLabel, "500 B")

        let medium = FormFile(url: URL(fileURLWithPath: "/tmp/test"), name: "test.pdf", date: Date(), size: 5120)
        XCTAssertEqual(medium.sizeLabel, "5 KB")

        let large = FormFile(url: URL(fileURLWithPath: "/tmp/test"), name: "test.pdf", date: Date(), size: 2_500_000)
        XCTAssertTrue(large.sizeLabel.contains("MB"))
    }

    func testFormFileIcon() {
        let pdf = FormFile(url: URL(fileURLWithPath: "/tmp/test.pdf"), name: "test.pdf", date: Date(), size: 100)
        XCTAssertEqual(pdf.icon, "doc.fill")

        let doc = FormFile(url: URL(fileURLWithPath: "/tmp/test.docx"), name: "test.docx", date: Date(), size: 100)
        XCTAssertEqual(doc.icon, "doc.text.fill")

        let xls = FormFile(url: URL(fileURLWithPath: "/tmp/test.xlsx"), name: "test.xlsx", date: Date(), size: 100)
        XCTAssertEqual(xls.icon, "tablecells.fill")

        let img = FormFile(url: URL(fileURLWithPath: "/tmp/test.jpg"), name: "test.jpg", date: Date(), size: 100)
        XCTAssertEqual(img.icon, "photo.fill")
    }

    // MARK: - SupplierWebsite

    func testSupplierWebsiteURL() {
        let site = SupplierWebsite(name: "Test", urlString: "https://example.com")
        XCTAssertNotNil(site.url)
        XCTAssertEqual(site.url?.absoluteString, "https://example.com")
    }

    // MARK: - PricePart

    func testPricePartProperties() {
        let part = PricePart(id: "test-1", name: "Mesh", category: "4' Galvanized", price: 50.0)
        XCTAssertEqual(part.id, "test-1")
        XCTAssertEqual(part.name, "Mesh")
        XCTAssertEqual(part.category, "4' Galvanized")
        XCTAssertEqual(part.price, 50.0)
    }

    // MARK: - AppTab

    func testAppTabCases() {
        let cases = AppTab.allCases
        XCTAssertEqual(cases.count, 5)
    }

    // MARK: - JobLocation

    func testJobLocationCoordinate() {
        let job = JobLocation(
            id: UUID(), customerName: "Test", address: "123 Main",
            latitude: 35.0, longitude: -85.0, date: Date(),
            category: "4' Chain Link", total: 1500
        )
        XCTAssertEqual(job.coordinate.latitude, 35.0, accuracy: 0.001)
        XCTAssertEqual(job.coordinate.longitude, -85.0, accuracy: 0.001)
    }

    // MARK: - VoiceMemo

    func testVoiceMemoURL() {
        let memo = VoiceMemo(id: UUID(), date: Date(), duration: 30, fileName: "test.m4a", label: "Memo 1")
        XCTAssertTrue(memo.url.absoluteString.contains("VoiceMemos"))
        XCTAssertTrue(memo.url.absoluteString.contains("test.m4a"))
    }

    // MARK: - SupplierContact

    func testSupplierContactInit() {
        let contact = SupplierContact(name: "John", phone: "555-1234", email: "john@test.com", notes: "Rep")
        XCTAssertEqual(contact.name, "John")
        XCTAssertEqual(contact.phone, "555-1234")
        XCTAssertEqual(contact.email, "john@test.com")
        XCTAssertEqual(contact.notes, "Rep")
        XCTAssertNil(contact.websiteID)
    }

    // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    // MARK: - NEW TESTS: AuthManager & Roles
    // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    func testAuthManagerDefaultsToCrew() {
        let auth = AuthManager.shared
        // After logout or fresh state, role should be crew
        auth.logout()
        XCTAssertEqual(auth.currentRole, .crew)
        XCTAssertTrue(auth.isLoggedIn)
    }

    func testAuthManagerCrewPermissions() {
        let auth = AuthManager.shared
        auth.logout() // sets to .crew
        XCTAssertFalse(auth.canViewCosts, "Crew should not view costs")
        XCTAssertFalse(auth.canGenerateEstimates, "Crew should not generate estimates")
        XCTAssertFalse(auth.canViewDashboard, "Crew should not view dashboard")
        XCTAssertTrue(auth.canViewBids, "Crew should view bids")
        XCTAssertTrue(auth.canViewSettings, "Crew should view settings")
        XCTAssertFalse(auth.canUploadPrices, "Crew should not upload prices")
    }

    func testAuthManagerLeadPermissions() {
        let auth = AuthManager.shared
        // Save original PIN, set known PIN, login
        let originalPIN = auth.leadPIN
        auth.leadPIN = "1234"
        let result = auth.login(pin: "1234")
        XCTAssertTrue(result)
        XCTAssertEqual(auth.currentRole, .lead)

        XCTAssertTrue(auth.canViewCosts)
        XCTAssertTrue(auth.canGenerateEstimates)
        XCTAssertTrue(auth.canViewDashboard)
        XCTAssertTrue(auth.canViewBids)
        XCTAssertTrue(auth.canViewSettings)
        XCTAssertTrue(auth.canUploadPrices)

        // Restore
        auth.leadPIN = originalPIN
        auth.logout()
    }

    func testAuthManagerLoginFailure() {
        let auth = AuthManager.shared
        let originalPIN = auth.leadPIN
        auth.leadPIN = "5678"
        let result = auth.login(pin: "0000")
        XCTAssertFalse(result)
        // Should remain in previous role (crew after logout)
        auth.leadPIN = originalPIN
    }

    func testAuthManagerLogoutSwitchesToCrew() {
        let auth = AuthManager.shared
        let originalPIN = auth.leadPIN
        auth.leadPIN = "9999"
        _ = auth.login(pin: "9999")
        XCTAssertEqual(auth.currentRole, .lead)
        auth.logout()
        XCTAssertEqual(auth.currentRole, .crew, "Logout should switch to crew, not nil")
        auth.leadPIN = originalPIN
    }

    // MARK: - UserRole

    func testUserRoleCases() {
        let cases = UserRole.allCases
        XCTAssertEqual(cases.count, 2)
        XCTAssertEqual(UserRole.lead.rawValue, "Lead")
        XCTAssertEqual(UserRole.crew.rawValue, "Crew")
    }

    func testUserRoleIcons() {
        XCTAssertEqual(UserRole.lead.icon, "person.badge.key.fill")
        XCTAssertEqual(UserRole.crew.icon, "person.fill")
    }

    // MARK: - CustomerProfile

    func testCustomerProfileInit() {
        let profile = CustomerProfile(
            name: "Jane Doe",
            phone: "555-0100",
            email: "jane@test.com",
            address: "456 Oak St",
            notes: "VIP customer",
            source: "Referral"
        )
        XCTAssertEqual(profile.name, "Jane Doe")
        XCTAssertEqual(profile.phone, "555-0100")
        XCTAssertEqual(profile.email, "jane@test.com")
        XCTAssertEqual(profile.address, "456 Oak St")
        XCTAssertEqual(profile.notes, "VIP customer")
        XCTAssertEqual(profile.source, "Referral")
        XCTAssertTrue(profile.linkedBidIDs.isEmpty)
        XCTAssertTrue(profile.linkedLeadIDs.isEmpty)
    }

    func testCustomerProfileDefaults() {
        let profile = CustomerProfile(name: "Test")
        XCTAssertEqual(profile.phone, "")
        XCTAssertEqual(profile.email, "")
        XCTAssertEqual(profile.address, "")
        XCTAssertEqual(profile.notes, "")
        XCTAssertEqual(profile.source, "Manual")
    }

    func testCustomerProfileCodable() {
        let original = CustomerProfile(
            name: "Bob", phone: "555-9876", email: "bob@test.com",
            address: "789 Elm", notes: "Test note", source: "Meta Messenger"
        )
        let data = try! JSONEncoder().encode(original)
        let decoded = try! JSONDecoder().decode(CustomerProfile.self, from: data)
        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(decoded.name, original.name)
        XCTAssertEqual(decoded.phone, original.phone)
        XCTAssertEqual(decoded.email, original.email)
        XCTAssertEqual(decoded.address, original.address)
        XCTAssertEqual(decoded.notes, original.notes)
        XCTAssertEqual(decoded.source, original.source)
    }

    // MARK: - CustomerPayment

    func testCustomerPaymentInit() {
        let id = UUID()
        let payment = CustomerPayment(
            customerID: id,
            amount: 500.0,
            method: "Check",
            notes: "First payment"
        )
        XCTAssertEqual(payment.customerID, id)
        XCTAssertEqual(payment.amount, 500.0)
        XCTAssertEqual(payment.method, "Check")
        XCTAssertEqual(payment.notes, "First payment")
        XCTAssertNil(payment.checkImageFileName)
        XCTAssertTrue(payment.attachmentFileNames.isEmpty)
    }

    func testCustomerPaymentDefaults() {
        let payment = CustomerPayment(customerID: UUID())
        XCTAssertEqual(payment.amount, 0)
        XCTAssertEqual(payment.method, "Cash")
        XCTAssertEqual(payment.notes, "")
        XCTAssertNil(payment.bidID)
        XCTAssertNil(payment.checkImageFileName)
        XCTAssertTrue(payment.attachmentFileNames.isEmpty)
    }

    func testCustomerPaymentCodable() {
        let original = CustomerPayment(
            customerID: UUID(),
            amount: 1250.50,
            method: "Zelle",
            notes: "Half payment",
            attachmentFileNames: ["receipt1.jpg", "invoice.pdf"]
        )
        let data = try! JSONEncoder().encode(original)
        let decoded = try! JSONDecoder().decode(CustomerPayment.self, from: data)
        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(decoded.amount, original.amount, accuracy: 0.01)
        XCTAssertEqual(decoded.method, original.method)
        XCTAssertEqual(decoded.notes, original.notes)
        XCTAssertEqual(decoded.attachmentFileNames, ["receipt1.jpg", "invoice.pdf"])
    }

    func testCustomerPaymentCodableBackwardsCompatibility() {
        // Simulate old payment data without attachmentFileNames
        let json = """
        {
            "id": "A1B2C3D4-E5F6-7890-ABCD-EF1234567890",
            "customerID": "B1C2D3E4-F5A6-7890-ABCD-EF1234567890",
            "date": 0,
            "amount": 300.0,
            "method": "Cash",
            "notes": ""
        }
        """.data(using: .utf8)!
        let decoded = try! JSONDecoder().decode(CustomerPayment.self, from: json)
        XCTAssertTrue(decoded.attachmentFileNames.isEmpty, "Old data without attachmentFileNames should decode to empty array")
        XCTAssertNil(decoded.checkImageFileName)
    }

    func testCustomerPaymentIsImageFile() {
        XCTAssertTrue(CustomerPayment.isImageFile("photo.jpg"))
        XCTAssertTrue(CustomerPayment.isImageFile("photo.JPEG"))
        XCTAssertTrue(CustomerPayment.isImageFile("photo.png"))
        XCTAssertTrue(CustomerPayment.isImageFile("photo.heic"))
        XCTAssertFalse(CustomerPayment.isImageFile("document.pdf"))
        XCTAssertFalse(CustomerPayment.isImageFile("file.docx"))
    }

    // MARK: - CustomerDocument

    func testCustomerDocumentInit() {
        let id = UUID()
        let doc = CustomerDocument(
            customerID: id,
            name: "Contract",
            type: "Contract",
            fileName: "contract.pdf"
        )
        XCTAssertEqual(doc.customerID, id)
        XCTAssertEqual(doc.name, "Contract")
        XCTAssertEqual(doc.type, "Contract")
        XCTAssertEqual(doc.fileName, "contract.pdf")
        XCTAssertTrue(doc.hasFile)
    }

    func testCustomerDocumentFileChecks() {
        let imageDoc = CustomerDocument(customerID: UUID(), name: "Photo", fileName: "image.jpg")
        XCTAssertTrue(imageDoc.isImage)
        XCTAssertFalse(imageDoc.isPDF)
        XCTAssertTrue(imageDoc.hasFile)

        let pdfDoc = CustomerDocument(customerID: UUID(), name: "Invoice", fileName: "invoice.pdf")
        XCTAssertFalse(pdfDoc.isImage)
        XCTAssertTrue(pdfDoc.isPDF)

        let noFileDoc = CustomerDocument(customerID: UUID(), name: "Note")
        XCTAssertFalse(noFileDoc.hasFile)
        XCTAssertFalse(noFileDoc.isImage)
        XCTAssertFalse(noFileDoc.isPDF)
    }

    func testCustomerDocumentImageExtensions() {
        let extensions = ["jpg", "jpeg", "png", "heic"]
        for ext in extensions {
            let doc = CustomerDocument(customerID: UUID(), name: "Test", fileName: "file.\(ext)")
            XCTAssertTrue(doc.isImage, "\(ext) should be recognized as image")
        }
        let nonImages = ["pdf", "doc", "xlsx", "txt"]
        for ext in nonImages {
            let doc = CustomerDocument(customerID: UUID(), name: "Test", fileName: "file.\(ext)")
            XCTAssertFalse(doc.isImage, "\(ext) should not be recognized as image")
        }
    }

    // MARK: - CustomerStore CRUD

    func testCustomerStoreCRUD() {
        let store = CustomerStore.shared
        let initialCount = store.customers.count

        // Add
        let customer = CustomerProfile(name: "Test CRUD Customer", phone: "555-TEST")
        store.add(customer)
        XCTAssertEqual(store.customers.count, initialCount + 1)
        XCTAssertEqual(store.customers.first?.name, "Test CRUD Customer")

        // Update
        var updated = customer
        updated.name = "Updated Name"
        store.update(updated)
        let found = store.customer(for: customer.id)
        XCTAssertEqual(found?.name, "Updated Name")

        // Delete
        store.delete(customer)
        XCTAssertEqual(store.customers.count, initialCount)
        XCTAssertNil(store.customer(for: customer.id))
    }

    func testCustomerStorePaymentCRUD() {
        let store = CustomerStore.shared
        let customerID = UUID()

        // Add payment
        let payment = CustomerPayment(customerID: customerID, amount: 750, method: "Card")
        store.addPayment(payment)
        let payments = store.payments(for: customerID)
        XCTAssertTrue(payments.contains { $0.id == payment.id })

        // Total
        let total = store.totalPayments(for: customerID)
        XCTAssertEqual(total, 750, accuracy: 0.01)

        // Delete payment
        store.deletePayment(payment)
        let afterDelete = store.payments(for: customerID)
        XCTAssertFalse(afterDelete.contains { $0.id == payment.id })
    }

    func testCustomerStoreLinkBid() {
        let store = CustomerStore.shared
        let customer = CustomerProfile(name: "Link Test")
        store.add(customer)

        let bidID = UUID()
        store.linkBid(bidID, to: customer.id)
        let found = store.customer(for: customer.id)
        XCTAssertTrue(found?.linkedBidIDs.contains(bidID) ?? false)

        // No duplicate links
        store.linkBid(bidID, to: customer.id)
        let afterDupe = store.customer(for: customer.id)
        XCTAssertEqual(afterDupe?.linkedBidIDs.filter { $0 == bidID }.count, 1)

        store.delete(customer)
    }

    func testCustomerStoreLinkLead() {
        let store = CustomerStore.shared
        let customer = CustomerProfile(name: "Lead Link Test")
        store.add(customer)

        let leadID = UUID()
        store.linkLead(leadID, to: customer.id)
        let found = store.customer(for: customer.id)
        XCTAssertTrue(found?.linkedLeadIDs.contains(leadID) ?? false)

        store.delete(customer)
    }

    // MARK: - Admin PIN Setup

    func testAdminPINSetupFlow() {
        let auth = AuthManager.shared
        let originalPIN = auth.leadPIN
        let originalHasSet = auth.hasSetAdminPIN

        // Reset state
        auth.leadPIN = "0000"

        // Set new PIN
        auth.leadPIN = "4321"
        auth.markAdminPINSet()
        XCTAssertTrue(auth.hasSetAdminPIN)
        XCTAssertEqual(auth.leadPIN, "4321")

        // Login with new PIN
        let result = auth.login(pin: "4321")
        XCTAssertTrue(result)
        XCTAssertEqual(auth.currentRole, .lead)

        // Old default PIN should not work
        let oldResult = auth.login(pin: "0000")
        XCTAssertFalse(oldResult)

        // Restore
        auth.leadPIN = originalPIN
        auth.logout()
        // Note: hasSetAdminPIN can't be unset without UserDefaults manipulation
    }

    func testNeedsAdminPINSetup() {
        let auth = AuthManager.shared
        let originalPIN = auth.leadPIN

        // When crew, should not need setup
        auth.logout()
        XCTAssertFalse(auth.needsAdminPINSetup, "Crew should not need admin PIN setup")

        // Restore
        auth.leadPIN = originalPIN
    }

    // MARK: - PreferredMaps

    func testPreferredMapsCases() {
        let cases = PreferredMaps.allCases
        XCTAssertEqual(cases.count, 2)
        XCTAssertEqual(PreferredMaps.apple.rawValue, "Apple Maps")
        XCTAssertEqual(PreferredMaps.google.rawValue, "Google Maps")
    }

    // MARK: - Multi-Estimate Merging

    func testMultipleEstimatesMerge() {
        let items1 = [
            MaterialLineItem(category: "Posts", name: "Post", quantity: 10, unit: "ea", unitPrice: 5.00),
        ]
        let items2 = [
            MaterialLineItem(category: "Pickets", name: "Picket", quantity: 50, unit: "ea", unitPrice: 2.00),
        ]
        let estimate1 = EstimateSummary(
            fenceDescription: "4' Chain Link", items: items1, laborTotal: 200, removalFootage: 0
        )
        let estimate2 = EstimateSummary(
            fenceDescription: "6' Cedar", items: items2, laborTotal: 300, removalFootage: 0
        )

        // Simulate merging like EstimateResultView does
        let allItems = estimate1.items + estimate2.items
        let totalLabor = estimate1.laborTotal + estimate2.laborTotal
        XCTAssertEqual(allItems.count, 2)
        XCTAssertEqual(totalLabor, 500.0, accuracy: 0.01)
    }

    // MARK: - Profit Margin Calculation

    func testProfitMarginCalculation() {
        let items = [
            MaterialLineItem(category: "Posts", name: "Post", quantity: 10, unit: "ea", unitPrice: 10.00),
        ]
        let summary = EstimateSummary(
            fenceDescription: "Test", items: items, laborTotal: 500, removalFootage: 0
        )
        let grandTotal = summary.grandTotal
        XCTAssertGreaterThan(grandTotal, 0)

        // Labor is treated as profit
        let profitPercent = (summary.laborTotal / grandTotal) * 100
        XCTAssertGreaterThan(profitPercent, 0)
        XCTAssertLessThanOrEqual(profitPercent, 100)

        // Check against base margin
        let settings = AppSettings()
        let isBelowMargin = profitPercent < settings.baseProfitMargin
        // With $100 material + tax and $500 labor, profit should be well above 20%
        XCTAssertFalse(isBelowMargin, "Profit should be above base margin with high labor relative to material")
    }

    func testProfitMarginBelowBase() {
        let items = [
            MaterialLineItem(category: "Posts", name: "Post", quantity: 100, unit: "ea", unitPrice: 50.00),
        ]
        let summary = EstimateSummary(
            fenceDescription: "Test", items: items, laborTotal: 100, removalFootage: 0
        )
        let grandTotal = summary.grandTotal
        let profitPercent = (summary.laborTotal / grandTotal) * 100

        let settings = AppSettings()
        // $5000 material + tax, only $100 labor => very low profit %
        XCTAssertTrue(profitPercent < settings.baseProfitMargin, "Profit should be below base margin with low labor relative to material")
    }
}
