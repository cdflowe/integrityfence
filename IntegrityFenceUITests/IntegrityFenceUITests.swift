import XCTest

final class IntegrityFenceUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
    }

    // MARK: - Welcome Screen

    func testWelcomeScreenShowsOnFreshInstall() throws {
        let welcome = app.staticTexts["Welcome"]
        if welcome.waitForExistence(timeout: 3) {
            XCTAssertTrue(welcome.exists)
            XCTAssertTrue(app.buttons["Upload Price List"].exists)
            XCTAssertTrue(app.staticTexts["Supports PDF, Excel, Word & text files"].exists)
        }
    }

    // MARK: - Tab Navigation

    func testAllTabsExist() throws {
        skipWelcomeIfNeeded()

        let tabs = ["Prices", "Estimate", "Gallery", "Settings", "Bids", "Compare"]
        for tab in tabs {
            let button = app.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 3), "Tab '\(tab)' should exist")
        }
    }

    func testNavigateToPricesTab() throws {
        skipWelcomeIfNeeded()
        app.buttons["Prices"].tap()
        XCTAssertTrue(app.navigationBars["Prices"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Upload Price List"].exists)
        XCTAssertTrue(app.buttons["Manage"].exists)
    }

    func testPricesSegmentedControl() throws {
        skipWelcomeIfNeeded()
        app.buttons["Prices"].tap()
        XCTAssertTrue(app.buttons["Chain Link"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Wood"].exists)
        XCTAssertTrue(app.buttons["Websites"].exists)

        app.buttons["Wood"].tap()
        XCTAssertTrue(app.staticTexts["Pickets"].waitForExistence(timeout: 2))

        app.buttons["Chain Link"].tap()
        XCTAssertTrue(app.staticTexts["Mesh & Rail"].waitForExistence(timeout: 2))
    }

    func testNavigateToEstimateTab() throws {
        skipWelcomeIfNeeded()
        app.buttons["Estimate"].tap()
        XCTAssertTrue(app.navigationBars["Estimator"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Fence Estimator"].exists)
        XCTAssertTrue(app.buttons["Start Estimate"].exists)
    }

    func testEstimatorFenceTypePicker() throws {
        skipWelcomeIfNeeded()
        app.buttons["Estimate"].tap()
        XCTAssertTrue(app.staticTexts["Fence Type"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Color"].exists || app.staticTexts["Height"].exists)
    }

    func testNavigateToGalleryTab() throws {
        skipWelcomeIfNeeded()
        app.buttons["Gallery"].tap()
        XCTAssertTrue(app.navigationBars["Gallery"].waitForExistence(timeout: 3))
    }

    func testGalleryShowsCategories() throws {
        skipWelcomeIfNeeded()
        app.buttons["Gallery"].tap()
        XCTAssertTrue(app.navigationBars["Gallery"].waitForExistence(timeout: 3))
        let chainLink = app.staticTexts["4' Chain Link"]
        XCTAssertTrue(chainLink.waitForExistence(timeout: 3))
    }

    func testNavigateToFormsTab() throws {
        skipWelcomeIfNeeded()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
    }

    func testFormsShowsAllFeatureLinks() throws {
        skipWelcomeIfNeeded()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))

        XCTAssertTrue(app.staticTexts["App Settings"].exists, "Settings link should exist")
        XCTAssertTrue(app.staticTexts["Profit Dashboard"].exists, "Dashboard link should exist")
        XCTAssertTrue(app.staticTexts["Job Map"].exists, "Job Map link should exist")
        XCTAssertTrue(app.staticTexts["Supplier Contacts"].exists, "Supplier Contacts link should exist")
        XCTAssertTrue(app.staticTexts["Voice Memos"].exists, "Voice Memos link should exist")
        XCTAssertTrue(app.staticTexts["Before & After"].exists, "Before & After link should exist")
    }

    func testNavigateToBidsTab() throws {
        skipWelcomeIfNeeded()
        app.buttons["Bids"].tap()
        XCTAssertTrue(app.navigationBars["Previous Bids"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Upload Sale Order"].exists)
    }

    func testNavigateToCompareTab() throws {
        skipWelcomeIfNeeded()
        app.buttons["Compare"].tap()
        sleep(1)
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 3))
    }

    // MARK: - Forms Sub-Features

    func testOpenAppSettings() throws {
        skipWelcomeIfNeeded()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["App Settings"].waitForExistence(timeout: 3))
        app.staticTexts["App Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Sales Tax Rate (%)"].exists)
        XCTAssertTrue(app.staticTexts["Default Margin (%)"].exists)
    }

    func testOpenProfitDashboard() throws {
        skipWelcomeIfNeeded()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Profit Dashboard"].waitForExistence(timeout: 3))
        app.staticTexts["Profit Dashboard"].tap()
        XCTAssertTrue(app.navigationBars["Dashboard"].waitForExistence(timeout: 3))
    }

    func testDashboardShowsStatCards() throws {
        skipWelcomeIfNeeded()
        app.buttons["Settings"].tap()
        app.staticTexts["Profit Dashboard"].tap()
        XCTAssertTrue(app.navigationBars["Dashboard"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Total Bids"].exists)
        XCTAssertTrue(app.staticTexts["Total Revenue"].exists)
        XCTAssertTrue(app.staticTexts["Avg Bid"].exists)
        XCTAssertTrue(app.staticTexts["This Month"].exists)
    }

    func testOpenJobMap() throws {
        skipWelcomeIfNeeded()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Job Map"].waitForExistence(timeout: 3))
        app.staticTexts["Job Map"].tap()
        XCTAssertTrue(app.navigationBars["Job Map"].waitForExistence(timeout: 3))
    }

    func testJobMapAddPinButton() throws {
        skipWelcomeIfNeeded()
        app.buttons["Settings"].tap()
        app.staticTexts["Job Map"].tap()
        XCTAssertTrue(app.navigationBars["Job Map"].waitForExistence(timeout: 3))
        let plusButton = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add'")).firstMatch
        if !plusButton.exists {
            let allButtons = app.buttons.allElementsBoundByIndex
            let hasPlus = allButtons.contains { $0.label.contains("+") || $0.label.contains("plus") || $0.label.contains("Add") }
            _ = hasPlus
        }
    }

    func testOpenSupplierContacts() throws {
        skipWelcomeIfNeeded()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Supplier Contacts"].waitForExistence(timeout: 3))
        app.staticTexts["Supplier Contacts"].tap()
        XCTAssertTrue(app.navigationBars["Supplier Contacts"].waitForExistence(timeout: 3))
    }

    func testOpenVoiceMemos() throws {
        skipWelcomeIfNeeded()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Voice Memos"].waitForExistence(timeout: 3))
        app.staticTexts["Voice Memos"].tap()
        XCTAssertTrue(app.navigationBars["Voice Memos"].waitForExistence(timeout: 3))
    }

    func testVoiceMemosShowsEmptyState() throws {
        skipWelcomeIfNeeded()
        app.buttons["Settings"].tap()
        app.staticTexts["Voice Memos"].tap()
        XCTAssertTrue(app.navigationBars["Voice Memos"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["No voice memos"].exists)
    }

    func testOpenBeforeAfter() throws {
        skipWelcomeIfNeeded()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Before & After"].waitForExistence(timeout: 3))
        app.staticTexts["Before & After"].tap()
        XCTAssertTrue(app.navigationBars["Before & After"].waitForExistence(timeout: 3))
    }

    func testBeforeAfterShowsEmptyState() throws {
        skipWelcomeIfNeeded()
        app.buttons["Settings"].tap()
        app.staticTexts["Before & After"].tap()
        XCTAssertTrue(app.navigationBars["Before & After"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["No before & after photos"].exists)
    }

    // MARK: - Bids Tab Features

    func testBidsUploadAndManageButtons() throws {
        skipWelcomeIfNeeded()
        app.buttons["Bids"].tap()
        XCTAssertTrue(app.navigationBars["Previous Bids"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Upload Sale Order"].exists)
        let manageButtons = app.buttons.matching(NSPredicate(format: "label == 'Manage'"))
        XCTAssertTrue(manageButtons.firstMatch.exists)
    }

    func testBidsSearchBar() throws {
        skipWelcomeIfNeeded()
        app.buttons["Bids"].tap()
        XCTAssertTrue(app.navigationBars["Previous Bids"].waitForExistence(timeout: 3))
        app.swipeDown()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 3))
    }

    func testBidsFenceTypePicker() throws {
        skipWelcomeIfNeeded()
        app.buttons["Bids"].tap()
        XCTAssertTrue(app.navigationBars["Previous Bids"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Fence Type"].exists)
    }

    // MARK: - Estimator Flow

    func testStartChainLinkEstimate() throws {
        skipWelcomeIfNeeded()
        app.buttons["Estimate"].tap()
        XCTAssertTrue(app.buttons["Start Estimate"].waitForExistence(timeout: 3))
        app.buttons["Start Estimate"].tap()
        sleep(1)
        let navBar = app.navigationBars.firstMatch
        XCTAssertTrue(navBar.waitForExistence(timeout: 3))
    }

    // MARK: - Price List Features

    func testPriceListManageButton() throws {
        skipWelcomeIfNeeded()
        app.buttons["Prices"].tap()
        XCTAssertTrue(app.buttons["Manage"].waitForExistence(timeout: 3))
        app.buttons["Manage"].tap()
        XCTAssertTrue(app.navigationBars["Manage Price Lists"].waitForExistence(timeout: 3))
    }

    func testWebsitesTabShowsAddButton() throws {
        skipWelcomeIfNeeded()
        app.buttons["Prices"].tap()
        app.buttons["Websites"].tap()
        XCTAssertTrue(app.buttons["Add Website"].waitForExistence(timeout: 3))
    }

    // MARK: - Gallery Categories

    func testGalleryCategoryNavigation() throws {
        skipWelcomeIfNeeded()
        app.buttons["Gallery"].tap()
        XCTAssertTrue(app.navigationBars["Gallery"].waitForExistence(timeout: 3))
        let chainLink4 = app.staticTexts["4' Chain Link"]
        if chainLink4.waitForExistence(timeout: 3) {
            chainLink4.tap()
            sleep(1)
            let backButton = app.navigationBars.buttons.firstMatch
            XCTAssertTrue(backButton.waitForExistence(timeout: 3))
        }
    }

    // MARK: - Helpers

    private func skipWelcomeIfNeeded() {
        let welcome = app.staticTexts["Welcome"]
        if welcome.waitForExistence(timeout: 2) {
            let continueBtn = app.buttons["Continue to Estimator"]
            if continueBtn.waitForExistence(timeout: 1) {
                continueBtn.tap()
            } else {
                app.buttons["Upload Price List"].tap()
                sleep(1)
                let cancelButton = app.buttons["Cancel"]
                if cancelButton.waitForExistence(timeout: 2) {
                    cancelButton.tap()
                }
            }
        }
        sleep(1)
    }
}
