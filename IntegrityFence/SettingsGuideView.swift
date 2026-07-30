import SwiftUI
import UIKit
import PDFKit

// MARK: - Settings Guide PDF Generator

struct SettingsGuideView: View {
    @State private var pdfURL: URL?
    @State private var showShare = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack {
            if let url = pdfURL {
                SettingsGuidePDFView(url: url)
                    .ignoresSafeArea(edges: .bottom)
            } else {
                ProgressView("Generating guide...")
                    .onAppear { generatePDF() }
            }
        }
        .navigationTitle("Settings Guide")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if pdfURL != nil {
                    Button {
                        showShare = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
        .sheet(isPresented: $showShare) {
            if let url = pdfURL {
                ShareSheet(items: [url])
            }
        }
    }

    private func generatePDF() {
        pdfURL = SettingsGuidePDFRenderer.render()
    }
}

// MARK: - PDF Kit Viewer

struct SettingsGuidePDFView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.document = PDFDocument(url: url)
        return pdfView
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}
}

// MARK: - PDF Renderer

enum SettingsGuidePDFRenderer {
    static func render() -> URL? {
        let pageW: CGFloat = 612
        let pageH: CGFloat = 792
        let margin: CGFloat = 40
        let contentW = pageW - margin * 2
        let orange = UIColor(red: 0.93, green: 0.55, blue: 0.14, alpha: 1.0)

        let format = UIGraphicsPDFRendererFormat()
        let renderer = UIGraphicsPDFRenderer(
            bounds: CGRect(x: 0, y: 0, width: pageW, height: pageH),
            format: format
        )

        let data = renderer.pdfData { ctx in
            var y: CGFloat = 0

            func newPage() {
                ctx.beginPage()
                y = margin
            }

            func ensureSpace(_ needed: CGFloat) {
                if y + needed > pageH - margin { newPage() }
            }

            @discardableResult
            func drawText(_ text: String, x: CGFloat, width: CGFloat,
                          font: UIFont, color: UIColor = .darkGray,
                          alignment: NSTextAlignment = .left) -> CGFloat {
                let style = NSMutableParagraphStyle()
                style.alignment = alignment
                style.lineBreakMode = .byWordWrapping
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font, .foregroundColor: color, .paragraphStyle: style
                ]
                let rect = CGRect(x: x, y: y, width: width, height: 999)
                let boundingRect = (text as NSString).boundingRect(
                    with: rect.size, options: .usesLineFragmentOrigin, attributes: attrs, context: nil
                )
                (text as NSString).draw(
                    in: CGRect(x: x, y: y, width: width, height: boundingRect.height),
                    withAttributes: attrs
                )
                let h = boundingRect.height
                y += h
                return h
            }

            func drawLine(color: UIColor = .lightGray) {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: margin, y: y))
                path.addLine(to: CGPoint(x: pageW - margin, y: y))
                color.setStroke()
                path.lineWidth = 0.5
                path.stroke()
                y += 8
            }

            func sectionTitle(_ title: String) {
                ensureSpace(40)
                y += 12
                drawText(title, x: margin, width: contentW,
                         font: .boldSystemFont(ofSize: 16), color: orange)
                y += 4
                drawLine(color: orange)
            }

            func subTitle(_ title: String) {
                ensureSpace(30)
                y += 8
                drawText(title, x: margin, width: contentW,
                         font: .boldSystemFont(ofSize: 12), color: .darkGray)
                y += 4
            }

            func body(_ text: String) {
                ensureSpace(20)
                drawText(text, x: margin, width: contentW,
                         font: .systemFont(ofSize: 11), color: .darkGray)
                y += 6
            }

            func bullet(_ text: String) {
                ensureSpace(18)
                drawText("•  \(text)", x: margin + 10, width: contentW - 10,
                         font: .systemFont(ofSize: 10.5), color: .darkGray)
                y += 3
            }

            func step(_ number: Int, _ text: String) {
                ensureSpace(18)
                drawText("\(number). \(text)", x: margin + 10, width: contentW - 10,
                         font: .systemFont(ofSize: 10.5), color: .darkGray)
                y += 3
            }

            // ==================== PAGE 1 ====================
            newPage()

            // Title
            if let logo = UIImage(named: "IntegrityLogo") {
                let logoH: CGFloat = 50
                let logoW = logoH * (logo.size.width / logo.size.height)
                logo.draw(in: CGRect(x: margin, y: y, width: logoW, height: logoH))
                y += logoH + 8
            }

            drawText("IntegrityFence App", x: margin, width: contentW,
                     font: .boldSystemFont(ofSize: 24), color: orange)
            y += 4
            drawText("Settings Configuration Guide", x: margin, width: contentW,
                     font: .systemFont(ofSize: 14), color: .gray)
            y += 16
            drawLine()
            y += 4
            body("This guide explains every section in the Settings tab and how to configure each feature. Settings are divided into Crew (all users) and Admin (lead role only) sections.")

            // ==================== CREW PIN ====================
            sectionTitle("1. Crew PIN")
            body("Set a 4-digit PIN that crew members use for identification. This PIN distinguishes crew-level access from admin-level access.")
            subTitle("How to Configure:")
            step(1, "Open Settings")
            step(2, "Under \"Crew Settings\", enter a 4-digit PIN")
            step(3, "Share this PIN with your crew members")
            body("Crew members enter this PIN at login to access the app with crew-level permissions (no cost visibility, no admin settings).")

            // ==================== CREW SYNC ====================
            sectionTitle("2. Crew Sync")
            body("Crew Sync connects all your team's devices so leads, jobs, and calendar events stay synchronized in real time using Firebase.")

            subTitle("Prerequisites:")
            bullet("A Google account to access Firebase Console")
            bullet("The GoogleService-Info.plist file added to the Xcode project")

            subTitle("Setting Up Firebase:")
            step(1, "Go to console.firebase.google.com")
            step(2, "Click \"Create a project\" and name it (e.g. IntegrityFence)")
            step(3, "Click \"Add app\" → iOS")
            step(4, "Enter the bundle ID: Springboard.IntegrityFence")
            step(5, "Download the GoogleService-Info.plist file")
            step(6, "Add it to the Xcode project (drag into the IntegrityFence folder)")
            step(7, "In Firebase Console, enable Authentication → Anonymous sign-in")
            step(8, "Enable Cloud Firestore (start in test mode)")

            subTitle("Creating a Crew:")
            step(1, "Open Settings → Crew Sync")
            step(2, "Tap \"Create a New Crew\"")
            step(3, "Enter your crew name and tap Create")
            step(4, "Share the generated invite code (e.g. IF-ABC123) with team members")

            subTitle("Joining a Crew:")
            step(1, "Open Settings → Crew Sync")
            step(2, "Tap \"Join an Existing Crew\"")
            step(3, "Enter the invite code from your admin")
            step(4, "Tap Join — your device will start syncing immediately")

            subTitle("Managing Members (Admin):")
            bullet("Tap a crew in \"Your Crews\" to expand details")
            bullet("View invite code, members, and online status")
            bullet("Tap the red minus icon to remove a member")
            bullet("Tap the + icon to add members from your other crews")

            // ==================== FILE STORAGE ====================
            sectionTitle("3. File Storage")
            body("Choose where photos, diagrams, and receipts are stored. Options include local device storage, iCloud Drive, Google Drive, Dropbox, or OneDrive.")

            subTitle("Using iCloud Drive:")
            step(1, "In Settings, tap \"Use iCloud Drive\"")
            step(2, "Navigate to iCloud Drive in the folder picker")
            step(3, "Create or select a folder (e.g. IntegrityFence)")
            step(4, "Files will sync across all your Apple devices signed into the same iCloud account")

            subTitle("Using Google Drive / Dropbox / OneDrive:")
            step(1, "Install the cloud provider's iOS app (Google Drive, Dropbox, etc.)")
            step(2, "Sign in to the cloud app")
            step(3, "In IntegrityFence Settings, tap \"Choose Custom Folder\"")
            step(4, "In the folder picker, navigate to the cloud provider's folder")
            step(5, "Select or create a folder")

            subTitle("Resetting Storage:")
            bullet("Tap \"Reset\" next to the current storage provider")
            bullet("New files will save locally; existing cloud files remain untouched")

            // ==================== MAPS PREFERENCE ====================
            sectionTitle("4. Navigation (Maps)")
            body("Choose which maps app opens when you tap a customer address anywhere in the app.")

            subTitle("Options:")
            bullet("Apple Maps — built-in iOS Maps app")
            bullet("Google Maps — requires the Google Maps app installed")
            body("Select your preferred option from the picker in Settings.")

            // ==================== ADMIN PIN ====================
            sectionTitle("5. Admin PIN (Admin Only)")
            body("The Admin PIN unlocks full access including cost visibility, pricing, margins, and all admin settings. This is different from the Crew PIN.")

            subTitle("How to Configure:")
            step(1, "In Settings under \"Admin Settings\", enter a 4-digit PIN")
            step(2, "Keep this PIN private — only share with trusted administrators")
            body("To switch roles, use the role switcher on the Login/Home screen and enter the appropriate PIN.")

            // ==================== BRANDING ====================
            sectionTitle("6. Branding (Admin Only)")
            body("Customize the app's appearance with your company colors and logo. Changes appear throughout the app and on generated PDFs/estimates.")

            subTitle("Accent Color:")
            bullet("Choose from preset colors (Orange, Blue, Green, Red, Purple, Teal)")
            bullet("Or use the custom color picker for any color")
            bullet("Tap \"Reset Color\" to revert to default orange")

            subTitle("Company Logo:")
            step(1, "Tap \"Upload\" next to Company Logo")
            step(2, "Select your logo image from Photos")
            step(3, "The logo appears on estimates, PDFs, and the app header")
            step(4, "Tap \"Reset Logo\" to remove your custom logo")

            // ==================== CALENDAR SYNC ====================
            sectionTitle("7. Calendar Sync (Admin Only)")
            body("Sync scheduled leads and jobs to your phone's calendar. Supports Google Calendar, Outlook, and iCloud Calendar.")

            subTitle("Initial Setup:")
            step(1, "First, add your calendar account to iOS:")
            body("    Go to iPhone Settings → Calendar → Accounts → Add Account")
            bullet("    Select Google, Outlook, or Exchange")
            bullet("    Sign in and enable Calendar sync")
            step(2, "In IntegrityFence Settings, tap \"Connect Calendar\"")
            step(3, "Grant calendar access when prompted")
            step(4, "Select which calendar to sync to")

            subTitle("Changing Calendar:")
            bullet("Tap \"Change Calendar\" to pick a different calendar")
            bullet("All providers (Google, Outlook, iCloud) appear if configured in iOS")

            subTitle("How It Works:")
            bullet("Leads with a scheduled date auto-create calendar events")
            bullet("Calendar events update when you change the lead's date")
            bullet("The \"Last Synced\" timestamp shows the most recent sync")

            // ==================== LEAD RESPONSE TIME ====================
            sectionTitle("8. Lead Response Time (Admin Only)")
            body("Set how long a new lead can go without receiving an estimate before it's flagged as overdue.")

            subTitle("How to Configure:")
            step(1, "Tap the Lead Response Time picker")
            step(2, "Choose a time window (30 min to 72 hours)")

            subTitle("What Happens When a Lead is Overdue:")
            bullet("A red badge appears on the lead in the New Leads page")
            bullet("A notification badge appears on the Home tab")
            bullet("Overdue leads are highlighted to prompt faster follow-up")

            // ==================== META MESSENGER ====================
            sectionTitle("9. Meta Messenger (Admin Only)")
            body("Connect your Facebook Business Page to automatically import leads from Messenger conversations. When potential customers message your page, their info is pulled into the Leads tab.")

            subTitle("Prerequisites:")
            bullet("A Facebook Business Page")
            bullet("A Facebook Developer account (developers.facebook.com)")
            bullet("A Facebook App with Messenger product enabled")

            subTitle("How to Connect:")
            step(1, "Go to developers.facebook.com")
            step(2, "Create a new app (or select existing) → choose \"Business\" type")
            step(3, "Add the \"Messenger\" product to your app")
            step(4, "Under Messenger Settings, select your Page")
            step(5, "Generate a Page Access Token")
            step(6, "In IntegrityFence, tap \"Connect Meta Messenger\"")
            step(7, "Enter your Page Name, Page ID, and Access Token")
            step(8, "Tap Connect")

            subTitle("After Connection:")
            bullet("Toggle \"Auto-Import Leads\" ON to pull messages automatically")
            bullet("New Messenger contacts appear in your Leads tab")
            bullet("Tap \"Disconnect\" to remove the connection")

            // ==================== PRICING TEMPLATE ====================
            sectionTitle("10. Pricing Template / Training File (Admin Only)")
            body("The pricing template is an Excel (.xlsx) file that powers all pricing and fence type options in the app. It contains six sheets that control materials, estimates, and custom fence types.")

            subTitle("Excel File Overview — Six Sheets:")
            bullet("Master Parts List — every material with Part #, name, unit, and price")
            bullet("Wood BOM — bill of materials for each wood fence style (6' Pine, 6' Cedar, etc.)")
            bullet("Chain Link BOM — bill of materials for each chain link height (4', 5', 6')")
            bullet("Gate Parts — hardware lists for single and double gates (wood and chain link)")
            bullet("Labor & Rules — labor rates per fence type, tax rate, removal rates, and labor minimum")
            bullet("Custom Types — define your own fence types (Vinyl, Composite, Aluminum, or anything custom)")

            subTitle("Getting Started:")
            step(1, "Tap \"Training File\" in Settings to download the blank template")
            step(2, "Save it to Files, email it, or AirDrop to a computer")
            step(3, "Open it in Excel or Google Sheets")

            subTitle("Filling in the Master Parts List:")
            body("This sheet is the pricing database. Each row is one material item.")
            bullet("Part # — unique ID (e.g. WD-001 for wood, CH-001 for chain link)")
            bullet("Type — material category (Wood, Chain Link, or your custom type name)")
            bullet("Category — subcategory (Posts, Pickets, Rails, Fasteners, etc.)")
            bullet("Part Name — description of the item")
            bullet("Unit — how it's measured (each, lb, bag, set, roll)")
            bullet("Unit Price — your supplier's current price for one unit")
            bullet("Source — optional note for where the price came from (e.g. \"Invoice 5-29-26\")")
            body("Do not change column headers. You can add new rows for custom materials using any Part # prefix (e.g. CT-001, VL-001, CP-001).")

            subTitle("Filling in Labor & Rules:")
            body("This sheet sets rates that apply across all estimates.")
            bullet("Labor rates per fence type — $/ft for each style (e.g. 6' Pine Privacy = $4.50/ft)")
            bullet("Single Gate labor — flat rate added per single gate (e.g. $50/gate)")
            bullet("Double Gate labor — flat rate added per double gate (e.g. $100/gate)")
            bullet("Tax Rate — your local sales tax on materials (e.g. 9.75%)")
            bullet("Labor Minimum — minimum labor charge if calculated labor falls below (e.g. $700)")
            bullet("Removal Rate — charge per foot for old fence removal (e.g. $3.00/ft)")

            subTitle("Adding Custom Fence Types:")
            body("The Custom Types sheet lets you define fence types beyond wood and chain link. Each row creates a new fence type that appears as an option in the estimator.")
            bullet("Name — display name (e.g. \"6' Vinyl Privacy\", \"4' Aluminum\")")
            bullet("Category — grouping name (e.g. \"Vinyl\", \"Composite\", \"Aluminum\")")
            bullet("Height — fence height in feet")
            bullet("SectionWidth — distance between posts in feet (typically 6 or 8)")
            bullet("RailsPerSection — number of horizontal rails per section (0 for panel systems)")
            bullet("PicketStyle — \"Panel\" (one panel per section), \"Individual\" (pickets), or \"Horizontal\"")
            bullet("PicketsPerSection — panels per section (usually 1) or picket count")
            bullet("LaborRate — labor cost per linear foot for this fence type")
            bullet("Part ID columns (I through Q) — link to parts in the Master Parts List:")
            body("    PostPartID, RailPartID, PicketPartID, PostCapPartID, BracketPartID, WalkGatePartID, DoubleGatePartID, GateHingePartID, GateLatchPartID")
            body("Each Part ID must match a row in the Master Parts List so the app can pull the correct price. For example, if your vinyl post is VL-001 in the Master Parts List, enter VL-001 in the PostPartID column.")

            subTitle("Example — Adding a Custom Fence Type:")
            step(1, "Add your parts to the Master Parts List (e.g. CT-001 Post at $200, CT-002 Rail at $5)")
            step(2, "Add a row in Custom Types with the fence name, height, labor rate, and Part IDs")
            step(3, "Save and upload — the new type appears in the estimator automatically")

            subTitle("Uploading Your Completed File:")
            step(1, "Tap \"Manage/Upload Price Training File\" in Settings")
            step(2, "Tap the upload button and select your .xlsx file")
            step(3, "A preview shows all detected prices, labor rates, and settings")
            step(4, "Tap \"Update All Prices\" to apply everything")
            step(5, "Verify in the Prices tab that all prices loaded correctly")
            body("The app reads all six sheets in one import: material prices update, labor rates apply, and any custom fence types are created automatically.")

            subTitle("Managing Price Files:")
            bullet("View all uploaded price lists with date and details")
            bullet("Swipe left on any file to delete it")
            bullet("Tap \"Remove All & Reset Prices\" to clear everything and start fresh")
            bullet("Re-upload anytime when supplier prices change — prices overwrite, custom types won't duplicate")

            subTitle("Tips:")
            bullet("Part IDs like CT-07 and CT-007 are treated the same (zero-padding is handled automatically)")
            bullet("Wood BOM and Chain Link BOM sheets are read-only references — the app has built-in calculators for those")
            bullet("Custom fence types you define in the Excel show up alongside Wood and Chain Link in the estimator")
            bullet("You can also create custom fence types manually in Settings → Document Fence Types")

            // ==================== MILEAGE ====================
            sectionTitle("11. Mileage Tracking (Admin Only)")
            body("Track job site trips for tax deductions. The app uses GPS to record mileage when you check in at a job site from the Home screen.")

            subTitle("Configuration:")
            bullet("IRS Rate — the standard mileage deduction rate (2024: $0.67/mile)")
            bullet("Adjust annually when the IRS updates the rate")

            subTitle("Viewing Mileage:")
            bullet("\"This Year\" — total miles driven for job sites")
            bullet("\"Tax Deduction\" — calculated deduction (miles × IRS rate)")
            bullet("\"Total Trips\" — number of individual job site trips")

            subTitle("How to Track a Trip:")
            step(1, "From the Home screen, tap \"Check In\" when arriving at a job site")
            step(2, "The app records your start location via GPS")
            step(3, "When done, tap \"Check Out\" — the trip distance is calculated")

            // ==================== TAX / MARGINS / LABOR / REMOVAL ====================
            sectionTitle("12. Tax, Margins & Rates (Admin Only)")

            subTitle("Sales Tax Rate:")
            body("Enter your local sales tax percentage. This is applied to material costs in all estimates. Default: 9.75%")

            subTitle("Default Margin (%):")
            body("The company margin percentage added on top of job subtotals when generating customer-facing estimates. Default: 30%")

            subTitle("Base Profit Margin (%):")
            body("The minimum acceptable profit percentage. Labor = Profit in this app's model. Bids below this threshold are flagged red as a warning. Default: 20%")

            subTitle("Labor Rates:")
            bullet("Chain Link — labor cost per linear foot for chain link fence installation")
            bullet("Wood — rates are built into each wood fence style (not editable here)")

            subTitle("Removal Rates:")
            bullet("Removal Rate ($/ft) — total charge per foot of old fence removed")
            bullet("Crew Payout ($/ft) — what you pay the crew per foot for removal labor")
            bullet("Company Margin ($/ft) — your profit per foot on removal work")
            body("Note: Removal Rate should equal Crew Payout + Company Margin.")

            subTitle("Disposal:")
            bullet("Cost Per Load — what the dump charges per load of debris")
            bullet("Feet Per Load — how many feet of old fence fit in one load")
            body("The app calculates disposal loads automatically based on removal footage.")

            // ==================== FOOTER ====================
            ensureSpace(60)
            y += 20
            drawLine(color: orange)
            y += 6
            drawText("Integrity Fence & Outdoor Co. — App Settings Guide",
                     x: margin, width: contentW,
                     font: .italicSystemFont(ofSize: 9), color: .gray, alignment: .center)
            y += 4
            drawText("Generated by IntegrityFence App",
                     x: margin, width: contentW,
                     font: .italicSystemFont(ofSize: 8), color: .lightGray, alignment: .center)
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("IntegrityFence_Settings_Guide.pdf")
        do {
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }
}
