import SwiftUI
import UniformTypeIdentifiers

enum FenceCategory: String, CaseIterable, Identifiable {
    case chainLink = "Chain Link"
    case wood = "Wood"
    var id: String { rawValue }
}

enum AppTab: Int, CaseIterable {
    case prices, home, schedule, gallery, bids
}

struct ContentView: View {
    @State private var selectedTab: AppTab = .home
    @State private var priceStore = PriceStore.shared
    @State private var hasSeenWelcome = UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")
    @State private var tabResetID = UUID()
    @State private var auth = AuthManager.shared
    @State private var leadStore = LeadStore.shared

    init() {
        // Save estimate template to Company Forms on first use
        if !UserDefaults.standard.bool(forKey: "hasCreatedEstimateTemplate") {
            EstimatePDFRenderer.saveTemplateToForms()
            UserDefaults.standard.set(true, forKey: "hasCreatedEstimateTemplate")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if auth.needsAdminPINSetup {
                AdminPINSetupView()
            } else if !hasSeenWelcome {
                NavigationStack {
                    WelcomeUploadView {
                        withAnimation {
                            hasSeenWelcome = true
                            selectedTab = .home
                        }
                    }
                }
            } else {
                NavigationStack {
                    Group {
                        switch selectedTab {
                        case .prices:
                            PriceListView()
                        case .home:
                            EstimatorHomeView()
                        case .schedule:
                            ScheduleView()
                        case .gallery:
                            GalleryView()
                        case .bids:
                            if auth.canViewBids {
                                PreviousBidsView()
                            } else {
                                crewRestrictedView("Bids", icon: "lock.fill")
                            }
                        }
                    }
                }
                .id(tabResetID)
                .onChange(of: selectedTab) { _, _ in
                    // Dismiss any presented sheets/fullScreenCovers first
                    NotificationCenter.default.post(name: .dismissAllModals, object: nil)
                    // Then reset the navigation stack to root
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        tabResetID = UUID()
                    }
                }

                Divider()

                HStack(spacing: 0) {
                    ToolBarButton(icon: "house.fill", title: "Home",
                                  color: Theme.orange, tab: .home, selected: $selectedTab)
                    if auth.canViewCosts {
                        ToolBarButton(icon: "dollarsign.circle.fill", title: "Prices",
                                      color: .green, tab: .prices, selected: $selectedTab)
                        ToolBarButton(icon: "calendar.badge.clock", title: "Schedule",
                                      color: .blue, tab: .schedule, selected: $selectedTab,
                                      badgeCount: leadStore.attentionCount)
                    }
                    ToolBarButton(icon: "photo.fill.on.rectangle.fill", title: "Gallery",
                                  color: .teal, tab: .gallery, selected: $selectedTab)
                    if auth.canViewBids {
                        ToolBarButton(icon: "clock.arrow.circlepath", title: "Bids",
                                      color: .purple, tab: .bids, selected: $selectedTab)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 4)
                .background(Theme.cardBackground)
            }
        }
    }

    @ViewBuilder
    private func crewRestrictedView(_ feature: String, icon: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 48))
                .foregroundStyle(.tertiary)
            Text("\(feature) is restricted")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text("Lead access required")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .navigationTitle(feature)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Welcome Upload View

struct WelcomeUploadView: View {
    let onComplete: () -> Void

    enum PickerType { case folder, priceFile }
    enum RoleChoice { case none, owner, crew }

    @State private var step = 1
    @State private var storage = StorageManager.shared
    @State private var auth = AuthManager.shared
    @State private var activePicker: PickerType?
    @State private var showPicker = false
    @State private var importResult: ImportResult?
    @State private var showImportSheet = false
    @State private var uploadCount = 0
    @State private var roleChoice: RoleChoice = .none
    @State private var pinText = ""
    @State private var confirmPinText = ""
    @State private var pinError = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Spacer().frame(height: 20)

                AppLogoView(height: 100)

                if step == 1 {
                    // STEP 1: Owner or Crew Member
                    Text("Who are you?")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(Theme.orange)

                    Text("This determines what you can see and do in the app")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    HStack(spacing: 16) {
                        // Owner card
                        Button {
                            withAnimation { roleChoice = .owner }
                        } label: {
                            VStack(spacing: 12) {
                                Image(systemName: "person.badge.key.fill")
                                    .font(.system(size: 36))
                                    .foregroundStyle(roleChoice == .owner ? .white : Theme.orange)
                                Text("Owner")
                                    .font(.headline)
                                    .foregroundStyle(roleChoice == .owner ? .white : .primary)
                                Text("Full access to pricing, bids, and settings")
                                    .font(.caption2)
                                    .foregroundStyle(roleChoice == .owner ? .white.opacity(0.8) : .secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                            .padding(.horizontal, 12)
                            .background(roleChoice == .owner ? Theme.orange : Theme.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(roleChoice == .owner ? Theme.orange : Color.gray.opacity(0.3), lineWidth: 2)
                            )
                        }
                        .buttonStyle(.plain)

                        // Crew card
                        Button {
                            withAnimation { roleChoice = .crew }
                        } label: {
                            VStack(spacing: 12) {
                                Image(systemName: "person.3.fill")
                                    .font(.system(size: 36))
                                    .foregroundStyle(roleChoice == .crew ? .white : .blue)
                                Text("Crew Member")
                                    .font(.headline)
                                    .foregroundStyle(roleChoice == .crew ? .white : .primary)
                                Text("View jobs, photos, and pickup lists")
                                    .font(.caption2)
                                    .foregroundStyle(roleChoice == .crew ? .white.opacity(0.8) : .secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                            .padding(.horizontal, 12)
                            .background(roleChoice == .crew ? Color.blue : Theme.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(roleChoice == .crew ? Color.blue : Color.gray.opacity(0.3), lineWidth: 2)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 24)

                    if roleChoice != .none {
                        continueButton {
                            withAnimation {
                                if roleChoice == .owner {
                                    step = 2  // Owner: select folder next
                                } else if auth.crewPINEnabled {
                                    step = 5  // Crew: set crew PIN
                                } else {
                                    // Crew PIN disabled — skip straight to finish
                                    finishOnboarding()
                                }
                            }
                        }
                    }

                } else if step == 2 {
                    // STEP 2 (Owner): Folder selection
                    Text("Select Working Folder")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(Theme.orange)

                    Text("This folder stores your price lists, photos, and documents")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    if storage.hasStorageFolder {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(Theme.orange)
                            Text(storage.storagePath)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(Theme.orange.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 24)
                    }

                    Button {
                        activePicker = .folder
                        showPicker = true
                    } label: {
                        HStack {
                            Image(systemName: "folder.badge.plus")
                            Text(storage.hasStorageFolder ? "Change Folder" : "Select Working Folder")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Theme.orange)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .padding(.horizontal, 24)

                    if storage.hasStorageFolder {
                        continueButton { withAnimation { step = 3 } }
                    }

                    Button {
                        withAnimation { step = 3 }
                    } label: {
                        Text("Skip for now")
                            .font(.body)
                            .fontWeight(.medium)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                } else if step == 3 {
                    // STEP 3 (Owner): Upload price sheet
                    Text("Upload Your Price Sheet")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(Theme.orange)

                    Text("This sets all your material prices, fence types, and labor rates")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    Button {
                        activePicker = .priceFile
                        showPicker = true
                    } label: {
                        HStack {
                            Image(systemName: "square.and.arrow.up")
                            Text("Upload Price Sheet")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Theme.orange)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .padding(.horizontal, 24)

                    if uploadCount > 0 {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text("\(uploadCount) price \(uploadCount == 1 ? "sheet" : "sheets") uploaded")
                                .font(.subheadline)
                                .foregroundStyle(.green)
                        }

                        continueButton { withAnimation { step = 4 } }
                    }

                    Button {
                        withAnimation { step = 4 }
                    } label: {
                        Text("Skip for now")
                            .font(.body)
                            .fontWeight(.medium)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                    VStack(spacing: 8) {
                        Image(systemName: "doc.text.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(.tertiary)
                        Text("Upload your Excel price list with parts and pricing. You can also do this later in Settings.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 32)
                    .padding(.top, 20)

                } else if step == 4 {
                    // STEP 4 (Owner): Set Admin PIN
                    Text("Set Your Admin PIN")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(Theme.orange)

                    Text("This PIN protects access to pricing, costs, and admin settings. Keep it private.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    pinEntryFields(label: "Create PIN", text: $pinText)
                    pinEntryFields(label: "Confirm PIN", text: $confirmPinText)

                    if !pinError.isEmpty {
                        Text(pinError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    Button {
                        setAdminPIN()
                    } label: {
                        HStack {
                            Image(systemName: "lock.shield.fill")
                            Text("Set Admin PIN & Start")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(canSetPIN ? Theme.orange : Color.gray)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .disabled(!canSetPIN)
                    .padding(.horizontal, 24)

                } else if step == 5 {
                    // STEP 5 (Crew): Set Crew PIN
                    Text("Set Your Crew PIN")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(.blue)

                    Text("This PIN identifies you as a crew member. Your admin will share this PIN with you, or set one now for this device.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    pinEntryFields(label: "Crew PIN", text: $pinText)
                    pinEntryFields(label: "Confirm PIN", text: $confirmPinText)

                    if !pinError.isEmpty {
                        Text(pinError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    Button {
                        setCrewPIN()
                    } label: {
                        HStack {
                            Image(systemName: "person.3.fill")
                            Text("Set Crew PIN & Start")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(canSetPIN ? Color.blue : Color.gray)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .disabled(!canSetPIN)
                    .padding(.horizontal, 24)
                }

                Spacer()
            }
        }
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $showPicker,
            allowedContentTypes: activePicker == .folder ? [.folder] : [
                UTType.pdf,
                UTType.plainText,
                UTType.commaSeparatedText,
                UTType(filenameExtension: "xlsx") ?? .data,
                UTType(filenameExtension: "xls") ?? .data,
                UTType(filenameExtension: "doc") ?? .data,
                UTType(filenameExtension: "docx") ?? .data,
            ]
        ) { result in
            if case .success(let url) = result {
                if activePicker == .folder {
                    storage.setStorageFolder(url)
                } else {
                    let parsed = PriceImporter.parse(url: url)
                    if !parsed.prices.isEmpty {
                        importResult = parsed
                        showImportSheet = true
                    }
                    _ = StorageManager.shared.savePriceList(from: url)
                }
            }
        }
        .sheet(isPresented: $showImportSheet) {
            if let importResult {
                ImportPreviewSheet(result: importResult, priceStore: PriceStore.shared) {
                    showImportSheet = false
                    uploadCount += 1
                }
            }
        }
        .keyboardDismissButton()
    }

    // MARK: - Helpers

    @ViewBuilder
    private func continueButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text("Continue")
                    .fontWeight(.semibold)
                Image(systemName: "arrow.right")
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.green)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .padding(.horizontal, 24)
    }

    @ViewBuilder
    private func pinEntryFields(label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)

            TextField("Enter 4-digit PIN", text: text)
                .keyboardType(.numberPad)
                .font(.system(.title2, design: .monospaced))
                .multilineTextAlignment(.center)
                .padding(.vertical, 14)
                .background(Theme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(text.wrappedValue.count == 4 ? Theme.orange : Color.gray.opacity(0.3), lineWidth: 2)
                )
                .onChange(of: text.wrappedValue) { _, newVal in
                    let filtered = String(newVal.filter { $0.isNumber }.prefix(4))
                    text.wrappedValue = filtered
                    pinError = ""
                }
        }
        .padding(.horizontal, 24)
    }

    private var canSetPIN: Bool {
        pinText.count == 4 && confirmPinText.count == 4
    }

    private func setAdminPIN() {
        guard pinText.count == 4, confirmPinText.count == 4 else {
            pinError = "PIN must be 4 digits"
            return
        }
        guard pinText == confirmPinText else {
            pinError = "PINs don't match"
            return
        }
        auth.leadPIN = pinText
        auth.markAdminPINSet()
        _ = auth.login(pin: pinText)
        finishOnboarding()
    }

    private func setCrewPIN() {
        guard pinText.count == 4, confirmPinText.count == 4 else {
            pinError = "PIN must be 4 digits"
            return
        }
        guard pinText == confirmPinText else {
            pinError = "PINs don't match"
            return
        }
        auth.crewPIN = pinText
        finishOnboarding()
    }

    private func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        onComplete()
    }
}

// MARK: - Estimator Home

struct EstimatorHomeView: View {
    @State private var navigateToEstimator = false
    @State private var navigateToJobs = false
    @State private var navigateToNewLeads = false
    @State private var navigateToCustomerProfiles = false
    @State private var leadStore = LeadStore.shared
    @State private var auth = AuthManager.shared
    @State private var showCrewMessage = false
    @State private var showTextMessage = false
    @State private var showJoinCrewNudge = false
    @State private var crewSync = CrewSyncManager.shared

    private var activeJobCount: Int {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let weekStart = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today)),
              let weekEnd = cal.date(byAdding: .weekOfYear, value: 1, to: weekStart)
        else { return 0 }
        return leadStore.leads.filter { lead in
            guard let scheduled = lead.scheduledDate else { return false }
            guard lead.status == .scheduled || lead.status == .won || lead.status == .estimated else { return false }
            let days = LeadStore.durationDays(for: lead)
            let startDay = cal.startOfDay(for: scheduled)
            let endDay = cal.date(byAdding: .day, value: max(days, 1), to: startDay) ?? startDay.addingTimeInterval(86400)
            return startDay < weekEnd && endDay > today
        }.count
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                // Offline banner
                if crewSync.isOffline && crewSync.isFirebaseReady {
                    HStack(spacing: 8) {
                        Image(systemName: "wifi.slash")
                            .font(.caption)
                        Text("You're offline — crew sync paused")
                            .font(.caption)
                            .fontWeight(.medium)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(.red.opacity(0.85))
                }

                AppLogoView(height: 120)
                    .padding(.top, crewSync.isOffline && crewSync.isFirebaseReady ? 8 : 24)

                Text(CompanyInfo.name)
                    .font(.title)
                    .fontWeight(.bold)
                    .foregroundStyle(Theme.orange)

                // Role badge
                if let role = auth.currentRole {
                    HStack(spacing: 6) {
                        Image(systemName: role.icon)
                            .font(.caption2)
                        Text("Logged in as \(role.rawValue)")
                            .font(.caption)
                            .fontWeight(.medium)
                    }
                    .foregroundStyle(role.color)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(role.color.opacity(0.12))
                    .clipShape(Capsule())
                }

                // Main action buttons
                VStack(spacing: 16) {
                    if auth.canGenerateEstimates {
                        HomeActionButton(
                            icon: "ruler.fill",
                            title: "Start Estimate",
                            subtitle: "Create a new fence estimate",
                            color: Theme.orange
                        ) {
                            navigateToEstimator = true
                        }
                    }

                    HomeActionButton(
                        icon: "hammer.fill",
                        title: "Jobs",
                        subtitle: "Current & upcoming jobs",
                        color: .green,
                        badgeCount: activeJobCount
                    ) {
                        navigateToJobs = true
                    }

                    if auth.currentRole == .lead {
                        HomeActionButton(
                            icon: "bell.badge.fill",
                            title: "Leads & Jobs",
                            subtitle: leadStore.overdueLeads.isEmpty
                                ? "Incoming messages & inquiries"
                                : "\(leadStore.overdueLeads.count) overdue — needs estimate",
                            color: leadStore.overdueLeads.isEmpty ? .purple : .red,
                            badgeCount: leadStore.attentionCount
                        ) {
                            navigateToNewLeads = true
                        }
                    }

                    HomeActionButton(
                        icon: "person.crop.rectangle.stack.fill",
                        title: "Customer Profiles",
                        subtitle: "Contact info, documents & payments",
                        color: .teal
                    ) {
                        navigateToCustomerProfiles = true
                    }

                    if crewSync.isConnected {
                        // Firebase connected + in a crew → crew messaging
                        HomeActionButton(
                            icon: "bubble.left.fill",
                            title: "Message Crew",
                            subtitle: crewSync.crewName,
                            color: .blue,
                            badgeCount: crewSync.members.count
                        ) {
                            showCrewMessage = true
                        }
                    } else if crewSync.isFirebaseReady {
                        // Firebase connected but no crew joined → nudge
                        HomeActionButton(
                            icon: "bubble.left.fill",
                            title: "Message Crew",
                            subtitle: "Join a crew first",
                            color: .blue
                        ) {
                            showJoinCrewNudge = true
                        }
                    } else {
                        // Firebase disconnected → native SMS
                        HomeActionButton(
                            icon: "message.fill",
                            title: "Send Message",
                            subtitle: "Text a customer",
                            color: .blue
                        ) {
                            if let url = URL(string: "sms:") {
                                UIApplication.shared.open(url)
                            }
                        }
                    }

                }
                .padding(.horizontal)

                // Mileage Tracker — inline start/stop
                MileageCardView()
                    .padding(.horizontal)
            }
            .padding(.bottom, 24)
        }
        .background(Theme.background)
        .navigationTitle("Home")
        .navigationBarTitleDisplayMode(.inline)
        .hamburgerMenu()
        .navigationDestination(isPresented: $navigateToEstimator) {
            EstimateConfigView()
        }
        .navigationDestination(isPresented: $navigateToJobs) {
            JobsView()
        }
        .navigationDestination(isPresented: $navigateToNewLeads) {
            NewLeadsView()
        }
        .navigationDestination(isPresented: $navigateToCustomerProfiles) {
            CustomerProfilesView()
        }
        .onReceive(NotificationCenter.default.publisher(for: .popToRoot)) { _ in
            navigateToEstimator = false
            navigateToJobs = false
            navigateToNewLeads = false
            navigateToCustomerProfiles = false
        }
        .alert("Hold Up", isPresented: $showJoinCrewNudge) {
            Button("OK") {}
        } message: {
            Text("Ah.....ok let's think about this. You should probably join a crew in settings before trying to message a crew, just saying.")
        }
        .sheet(isPresented: $showCrewMessage) {
            NavigationStack {
                CrewMessageSheet()
            }
            .dismissOnTabSwitch()
        }
        .sheet(isPresented: $showTextMessage) {
            NavigationStack {
                NewMessageSheet { phone, name in
                    showTextMessage = false
                }
            }
            .dismissOnTabSwitch()
        }
    }

}

// MARK: - Home Action Button

struct HomeActionButton: View {
    let icon: String
    let title: String
    let subtitle: String
    let color: Color
    var badgeCount: Int = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 24))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(color)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(color)
                        .clipShape(Circle())
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Estimate Builder View (customer info + fence sections)

struct EstimateConfigView: View {
    @State private var customerName: String
    @State private var customerPhone: String
    @State private var jobAddress: String
    @State private var jobNotes: String
    @State private var selectedCustomerID: UUID?
    @State private var customerStore = CustomerStore.shared

    // Fence sections (each is a completed estimate from an estimator)
    @State private var fenceSections: [(estimate: EstimateSummary, category: String)] = []
    @State private var showAddSection = false
    @State private var navigateToResult = false
    @State private var mergedResult: EstimateSummary?
    @State private var showResetAlert = false
    @State private var draftCleared = false

    init() {
        if let draft = EstimateDraftStore.shared.loadConfig() {
            _customerName = State(initialValue: draft.customerName)
            _customerPhone = State(initialValue: draft.customerPhone)
            _jobAddress = State(initialValue: draft.jobAddress)
            _jobNotes = State(initialValue: draft.jobNotes)
        } else {
            _customerName = State(initialValue: "")
            _customerPhone = State(initialValue: "")
            _jobAddress = State(initialValue: "")
            _jobNotes = State(initialValue: "")
        }
    }

    var body: some View {
        Form {
            // Customer Info
            Section("Customer Info") {
                if !customerStore.customers.isEmpty {
                    Picker("From Profile", selection: $selectedCustomerID) {
                        Text("Manual Entry").tag(UUID?.none)
                        ForEach(customerStore.customers) { c in
                            Text(c.name).tag(UUID?.some(c.id))
                        }
                    }
                    .tint(Theme.orange)
                    .onChange(of: selectedCustomerID) { _, newID in
                        if let id = newID, let c = customerStore.customer(for: id) {
                            draftCleared = false
                            customerName = c.name
                            customerPhone = c.phone
                            jobAddress = c.address
                        }
                    }
                }
                TextField("Customer Name", text: $customerName)
                TextField("Phone Number", text: $customerPhone)
                    .keyboardType(.phonePad)
                TextField("Job Site Address", text: $jobAddress)
                TextField("Notes", text: $jobNotes, axis: .vertical)
                    .lineLimit(3...6)

                if !customerName.trimmingCharacters(in: .whitespaces).isEmpty && selectedCustomerID == nil {
                    Button {
                        let profile = CustomerProfile(
                            name: customerName.trimmingCharacters(in: .whitespaces),
                            phone: customerPhone,
                            address: jobAddress
                        )
                        customerStore.add(profile)
                        selectedCustomerID = profile.id
                    } label: {
                        HStack {
                            Image(systemName: "person.crop.circle.badge.plus")
                                .foregroundStyle(Theme.orange)
                            Text("Add to Customer Profiles")
                                .foregroundStyle(Theme.orange)
                                .fontWeight(.medium)
                        }
                        .font(.subheadline)
                    }
                    .buttonStyle(.borderless)
                }
            }

            // Fence Sections
            Section {
                if fenceSections.isEmpty {
                    HStack {
                        Image(systemName: "rectangle.3.group")
                            .foregroundStyle(.tertiary)
                        Text("No fence sections added yet")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(Array(fenceSections.enumerated()), id: \.offset) { idx, section in
                        HStack(spacing: 10) {
                            Image(systemName: "\(idx + 1).circle.fill")
                                .foregroundStyle(Theme.orange)
                                .font(.title3)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(section.category)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                let totalFt = section.estimate.sections.reduce(0.0) { $0 + $1.footage }
                                if totalFt > 0 {
                                    Text("\(Int(totalFt)) ft")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(String(format: "$%.2f", section.estimate.grandTotal))
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(Theme.orange)
                            Button {
                                fenceSections.remove(at: idx)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.red.opacity(0.7))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Button {
                    showAddSection = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(.green)
                        Text(fenceSections.isEmpty ? "Add Fence Type" : "Add Another Fence Type")
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundStyle(.green)
                    }
                }
            } header: {
                HStack {
                    Text("Fence Sections")
                    Spacer()
                    if !fenceSections.isEmpty {
                        let grandTotal = fenceSections.reduce(0.0) { $0 + $1.estimate.grandTotal }
                        Text(String(format: "Total: $%.2f", grandTotal))
                            .font(.caption)
                            .foregroundStyle(Theme.orange)
                    }
                }
            } footer: {
                Text("Add one or more fence sections. Each can be a different type, height, or style.")
            }

            // Calculate button
            if !fenceSections.isEmpty {
                Section {
                    Button {
                        buildMergedResult()
                        clearConfigDraft()
                        navigateToResult = true
                    } label: {
                        HStack {
                            Spacer()
                            Text("Calculate Estimate")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Theme.orange)
                }
            }

            // Reset Draft
            if !customerName.trimmingCharacters(in: .whitespaces).isEmpty || !customerPhone.isEmpty || !jobAddress.isEmpty || !jobNotes.isEmpty || !fenceSections.isEmpty {
                Section {
                    Button(role: .destructive) {
                        showResetAlert = true
                    } label: {
                        HStack {
                            Image(systemName: "arrow.counterclockwise")
                            Text("Reset Estimate")
                        }
                        .font(.subheadline)
                    }
                } footer: {
                    Text("Clear all customer info and fence sections to start fresh.")
                }
            }

            // Quick Calculator
            Section {
                QuickCalcCard()
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .keyboardDismissButton()
        .navigationTitle("New Estimate")
        .alert("Reset Estimate?", isPresented: $showResetAlert) {
            Button("Reset", role: .destructive) {
                draftCleared = true
                customerName = ""
                customerPhone = ""
                jobAddress = ""
                jobNotes = ""
                fenceSections.removeAll()
                selectedCustomerID = nil
                clearConfigDraft()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will clear all customer info and fence sections. This cannot be undone.")
        }
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $showAddSection) {
            AddFenceSectionFlow { estimate, category in
                fenceSections.append((estimate, category))
                showAddSection = false
            }
            .dismissOnTabSwitch()
        }
        .navigationDestination(isPresented: $navigateToResult) {
            if let mergedResult {
                EstimateResultView(estimate: mergedResult, bidCategory: mergedCategory)
            }
        }
        .onChange(of: navigateToResult) { _, isActive in
            if !isActive && draftCleared {
                customerName = ""
                customerPhone = ""
                jobAddress = ""
                jobNotes = ""
                fenceSections.removeAll()
                selectedCustomerID = nil
                mergedResult = nil
            }
        }
        .onDisappear { saveConfigDraft() }
        .onChange(of: customerName) { _, _ in saveConfigDraft() }
        .onChange(of: customerPhone) { _, _ in saveConfigDraft() }
        .onChange(of: jobAddress) { _, _ in saveConfigDraft() }
        .onChange(of: jobNotes) { _, _ in saveConfigDraft() }
    }

    private func saveConfigDraft() {
        if draftCleared { return }
        var draft = EstimateDraftStore.ConfigDraftData()
        draft.customerName = customerName
        draft.customerPhone = customerPhone
        draft.jobAddress = jobAddress
        draft.jobNotes = jobNotes
        EstimateDraftStore.shared.saveConfig(draft)
    }

    private func clearConfigDraft() {
        draftCleared = true
        EstimateDraftStore.shared.clearConfig()
    }

    private var mergedCategory: String {
        fenceSections.map(\.category).filter { !$0.isEmpty }.joined(separator: " + ")
    }

    private func buildMergedResult() {
        let allItems = fenceSections.flatMap(\.estimate.items)
        let totalLabor = fenceSections.reduce(0.0) { $0 + $1.estimate.laborTotal }
        let totalRemoval = fenceSections.reduce(0.0) { $0 + $1.estimate.removalFootage }
        let allSections = fenceSections.flatMap(\.estimate.sections)
        let descriptions = fenceSections.map(\.category).filter { !$0.isEmpty }
        let combinedDesc = descriptions.joined(separator: " + ")

        mergedResult = EstimateSummary(
            fenceDescription: combinedDesc,
            items: allItems,
            laborTotal: totalLabor,
            removalFootage: totalRemoval,
            customerName: customerName,
            customerPhone: customerPhone,
            jobNotes: jobNotes,
            jobAddress: jobAddress,
            sections: allSections
        )
    }
}

// MARK: - Add Fence Type Flow

struct AddFenceSectionFlow: View {
    var onComplete: (EstimateSummary, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var expandedCard: String? = nil
    @State private var chainColor: ChainLinkColor = .galvanized
    @State private var chainHeight: FenceHeight = .four
    @State private var woodStyle: WoodFenceStyle = .cedarPrivacy6
    @State private var selectedDocType: CustomFenceType?
    @State private var navigateToEstimator = false
    @State private var docTypeStore = CustomFenceTypeStore.shared
    @State private var docStore = UploadedDocStore.shared
    @State private var priceStore = PriceStore.shared

    private var hasDoc: Bool { !docStore.priceLists.isEmpty }
    private var hasChainLink: Bool { hasDoc && !priceStore.chainLink.isEmpty }
    private var hasWood: Bool { hasDoc && priceStore.wood.cedarPicket6 > 0 || priceStore.wood.pinePicket6 > 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    AppLogoView(height: 60)
                        .padding(.top, 16)

                    Text("Add Fence Type")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(Theme.orange)

                    // Wire — always available (no price sheet needed)
                    VStack(spacing: 8) {
                        expandableCard(
                            id: "wire", label: "Wire",
                            icon: "line.3.horizontal.decrease", color: .brown
                        ) {
                            VStack(spacing: 12) {
                                goButton()
                            }
                        }
                    }
                    .padding(.horizontal)

                    if !hasDoc {
                        // No price sheet — show empty state
                        VStack(spacing: 16) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 48))
                                .foregroundStyle(.tertiary)
                            Text("No Price Sheet Uploaded")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                            Text("Upload a price sheet in Settings → Pricing Template to add fence types and start estimating.")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                        }
                        .padding(.vertical, 40)
                    } else {
                        Text("Tap a fence type to configure")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        VStack(spacing: 8) {
                            // Chain Link — only if prices loaded from doc
                            if hasChainLink {
                                expandableCard(
                                    id: "chainlink", label: "Chain Link",
                                    icon: "circle.grid.cross.fill", color: .green
                                ) {
                                    VStack(spacing: 12) {
                                        DropdownRow(label: "Color") {
                                            Picker("Color", selection: $chainColor) {
                                                ForEach(ChainLinkColor.allCases) { c in
                                                    Text(c.rawValue).tag(c)
                                                }
                                            }
                                        }
                                        DropdownRow(label: "Height") {
                                            Picker("Height", selection: $chainHeight) {
                                                ForEach(FenceHeight.allCases) { h in
                                                    Text(h.label).tag(h)
                                                }
                                            }
                                        }
                                        goButton()
                                    }
                                }
                            }

                            // Wood — only if prices loaded from doc
                            if hasWood {
                                expandableCard(
                                    id: "wood", label: "Wood",
                                    icon: "tree.fill", color: .orange
                                ) {
                                    VStack(spacing: 12) {
                                        DropdownRow(label: "Style") {
                                            Picker("Style", selection: $woodStyle) {
                                                ForEach(WoodFenceStyle.allCases) { s in
                                                    Text(s.rawValue).tag(s)
                                                }
                                            }
                                        }
                                        goButton()
                                    }
                                }
                            }

                            // Document fence types — each as its own expandable card
                            ForEach(docTypeStore.types) { ftype in
                                expandableCard(
                                    id: ftype.id.uuidString,
                                    label: ftype.displayName,
                                    icon: ftype.icon,
                                    color: ftype.color,
                                    subtitle: "$\(String(format: "%.2f", ftype.laborRatePerFoot))/ft labor"
                                ) {
                                    VStack(spacing: 12) {
                                        HStack {
                                            specBadge("\(ftype.heightFeet)' tall")
                                            specBadge("\(Int(ftype.sectionWidth))' sections")
                                            specBadge(ftype.picketStyle.rawValue)
                                        }
                                        goButton {
                                            selectedDocType = ftype
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal)
                    }
                }
                .padding(.bottom, 16)
            }
            .background(Theme.background)
            .navigationTitle("Add Fence Type")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $navigateToEstimator) {
                if expandedCard == "chainlink" {
                    ChainLinkEstimatorView(
                        color: chainColor, height: chainHeight
                    ) { estimate in
                        onComplete(estimate, "\(chainHeight.label) \(chainColor.rawValue) Chain Link")
                    }
                } else if expandedCard == "wood" {
                    WoodFenceEstimatorView(
                        style: woodStyle
                    ) { estimate in
                        onComplete(estimate, woodStyle.rawValue)
                    }
                } else if expandedCard == "wire" {
                    WireFenceEstimatorView { estimate in
                        onComplete(estimate, "Wire Fence")
                    }
                } else if let docType = selectedDocType {
                    CustomFenceEstimatorView(
                        fenceType: docType
                    ) { estimate in
                        onComplete(estimate, docType.displayName)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func expandableCard<Content: View>(
        id: String, label: String, icon: String, color: Color,
        subtitle: String = "",
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        VStack(spacing: 0) {
            // Header — tap to expand/collapse
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    expandedCard = expandedCard == id ? nil : id
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: icon)
                        .foregroundStyle(expandedCard == id ? .white : color)
                        .font(.title3)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        if !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.caption2)
                        }
                    }
                    .foregroundStyle(expandedCard == id ? .white : .primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(expandedCard == id ? .white.opacity(0.7) : .secondary)
                        .rotationEffect(.degrees(expandedCard == id ? 90 : 0))
                }
                .padding(12)
                .background(expandedCard == id ? Theme.orange : Theme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)

            // Expanded options
            if expandedCard == id {
                VStack(spacing: 0) {
                    content()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 12)
                .background(Theme.cardBackground.opacity(0.5))
                .clipShape(RoundedRectangle(cornerRadius: 0))
                .clipShape(.rect(bottomLeadingRadius: 10, bottomTrailingRadius: 10))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    @ViewBuilder
    private func goButton(preTap: (() -> Void)? = nil) -> some View {
        Button {
            preTap?()
            navigateToEstimator = true
        } label: {
            Text("Configure Section →")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Theme.orange)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    @ViewBuilder
    private func specBadge(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .fontWeight(.medium)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.gray.opacity(0.12))
            .clipShape(Capsule())
    }
}

// MARK: - Quick Calculator

struct QuickCalcCard: View {
    @State private var footageText = ""
    @State private var rateText = ""
    @State private var isExpanded = false
    @FocusState private var focusedField: QuickCalcField?

    enum QuickCalcField { case footage, rate }

    private var footage: Double { Double(footageText) ?? 0 }
    private var rate: Double { Double(rateText) ?? 0 }
    private var estimate: Double { footage * rate }

    var body: some View {
        VStack(spacing: 0) {
            // Header button
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "function")
                        .font(.title3)
                        .foregroundStyle(Theme.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Quick Calculator")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary)
                        Text("Ballpark estimate — footage × rate")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding()
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider()
                    .padding(.horizontal)

                VStack(spacing: 14) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Footage")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("0", text: $footageText)
                                .keyboardType(.decimalPad)
                                .focused($focusedField, equals: .footage)
                                .font(.title3)
                                .fontWeight(.medium)
                                .padding(10)
                                .background(Theme.background)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }

                        Text("×")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                            .padding(.top, 16)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("$/Foot")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("0", text: $rateText)
                                .keyboardType(.decimalPad)
                                .focused($focusedField, equals: .rate)
                                .font(.title3)
                                .fontWeight(.medium)
                                .padding(10)
                                .background(Theme.background)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    if estimate > 0 {
                        HStack {
                            Text("Estimate")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "$%.2f", estimate))
                                .font(.title2)
                                .fontWeight(.bold)
                                .foregroundStyle(Theme.orange)
                        }
                        .padding(.top, 4)
                    }

                    Button {
                        footageText = ""
                        rateText = ""
                    } label: {
                        Text("Clear")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding()
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button {
                            focusedField = nil
                        } label: {
                            Image(systemName: "keyboard.chevron.compact.down")
                                .font(.title3)
                                .foregroundStyle(Theme.orange)
                        }
                        .accessibilityLabel("Dismiss keyboard")
                    }
                }
            }
        }
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Reusable components

struct DropdownRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack {
            Text(label)
                .font(.body)
                .fontWeight(.medium)
            Spacer()
            content
                .tint(Theme.orange)
        }
        .padding()
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct ToolBarButton: View {
    let icon: String
    let title: String
    let color: Color
    let tab: AppTab
    @Binding var selected: AppTab
    var badgeCount: Int = 0

    private var isSelected: Bool { selected == tab }

    var body: some View {
        Button {
            selected = tab
        } label: {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .font(.system(size: 18))
                        .foregroundStyle(isSelected ? color : .gray)
                        .frame(width: 28, height: 22)
                    if badgeCount > 0 {
                        Text("\(badgeCount)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(.red)
                            .clipShape(Circle())
                            .offset(x: 6, y: -4)
                    }
                }
                Text(title)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(isSelected ? color : .secondary)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Hamburger Menu Modifier

struct HamburgerMenuModifier<ExtraItems: View>: ViewModifier {
    @State private var showMileageHistory = false
    @State private var showDashboard = false
    @State private var showSettings = false
    @State private var mileageLogURL: IdentifiableURL?
    @State private var auth = AuthManager.shared
    @State private var showAdminLogin = false
    let extraTrailingItems: ExtraItems

    init(extraTrailingItems: ExtraItems) {
        self.extraTrailingItems = extraTrailingItems
    }

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 16) {
                        extraTrailingItems
                        Menu {
                            Button {
                                showMileageHistory = true
                            } label: {
                                Label("Mileage History", systemImage: "car.fill")
                            }

                            Button {
                                if let url = MileageLogPDFRenderer.renderToFile() {
                                    mileageLogURL = IdentifiableURL(url: url)
                                }
                            } label: {
                                Label("IRS Mileage Log", systemImage: "doc.text.fill")
                            }

                            if auth.canViewDashboard {
                                Divider()

                                Button {
                                    showDashboard = true
                                } label: {
                                    Label("Stats Dashboard", systemImage: "chart.bar.fill")
                                }
                            }

                            if auth.canViewSettings {
                                Divider()

                                Button {
                                    showSettings = true
                                } label: {
                                    Label("Settings", systemImage: "gearshape.fill")
                                }
                            }

                            Divider()

                            if auth.currentRole == .lead {
                                Button(role: .destructive) {
                                    auth.logout()
                                } label: {
                                    Label("Switch to Crew", systemImage: "person.fill")
                                }
                            } else {
                                Button {
                                    showAdminLogin = true
                                } label: {
                                    Label("Admin Login", systemImage: "person.badge.key.fill")
                                }
                            }
                        } label: {
                            Image(systemName: "line.3.horizontal")
                                .font(.body)
                                .foregroundStyle(Theme.orange)
                        }
                    }
                }
            }
            .navigationDestination(isPresented: $showMileageHistory) {
                MileageHistoryView()
            }
            .navigationDestination(isPresented: $showDashboard) {
                DashboardView()
            }
            .navigationDestination(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(item: $mileageLogURL) { item in
                ShareSheet(items: [item.url])
                    .dismissOnTabSwitch()
            }
            .sheet(isPresented: $showAdminLogin) {
                AdminLoginSheet()
                    .dismissOnTabSwitch()
            }
    }
}

// MARK: - Admin Login Sheet

struct AdminLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var auth = AuthManager.shared
    @State private var enteredPIN = ""
    @State private var showError = false
    @State private var isShaking = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer()

                VStack(spacing: 16) {
                    Image(systemName: "person.badge.key.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(Theme.orange)

                    Text("Admin Login")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(Theme.orange)

                    Text("Enter Admin PIN")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer().frame(height: 48)

                // PIN dots
                HStack(spacing: 16) {
                    ForEach(0..<4, id: \.self) { index in
                        Circle()
                            .fill(index < enteredPIN.count ? Theme.orange : Color.gray.opacity(0.3))
                            .frame(width: 20, height: 20)
                            .overlay {
                                Circle()
                                    .stroke(Theme.orange.opacity(0.3), lineWidth: 1)
                            }
                    }
                }
                .offset(x: isShaking ? -10 : 0)
                .animation(
                    isShaking ? .default.repeatCount(3, autoreverses: true).speed(6) : .default,
                    value: isShaking
                )

                if showError {
                    Text("Incorrect PIN")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.top, 12)
                }

                Spacer().frame(height: 48)

                // Number pad
                VStack(spacing: 16) {
                    ForEach(0..<3, id: \.self) { row in
                        HStack(spacing: 24) {
                            ForEach(1...3, id: \.self) { col in
                                let number = row * 3 + col
                                PINButton(label: "\(number)") {
                                    appendDigit("\(number)")
                                }
                            }
                        }
                    }

                    HStack(spacing: 24) {
                        Color.clear.frame(width: 72, height: 72)

                        PINButton(label: "0") {
                            appendDigit("0")
                        }

                        Button {
                            if !enteredPIN.isEmpty {
                                enteredPIN.removeLast()
                                showError = false
                            }
                        } label: {
                            Image(systemName: "delete.backward.fill")
                                .font(.title2)
                                .foregroundStyle(.primary)
                                .frame(width: 72, height: 72)
                        }
                    }
                }

                Spacer()
            }
            .padding()
            .background(Theme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func appendDigit(_ digit: String) {
        guard enteredPIN.count < 4 else { return }
        enteredPIN += digit
        showError = false

        if enteredPIN.count == 4 {
            if auth.login(pin: enteredPIN) {
                dismiss()
            } else {
                showError = true
                isShaking = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    isShaking = false
                    enteredPIN = ""
                }
            }
        }
    }
}

extension View {
    func hamburgerMenu() -> some View {
        modifier(HamburgerMenuModifier(extraTrailingItems: EmptyView()))
    }

    func hamburgerMenu<V: View>(@ViewBuilder extraTrailingItems: () -> V) -> some View {
        modifier(HamburgerMenuModifier(extraTrailingItems: extraTrailingItems()))
    }
}

// MARK: - Dismiss on Tab Switch Modifier
// Apply .dismissOnTabSwitch() to any sheet/fullScreenCover content
// so it auto-dismisses when the user taps a tab button.

struct DismissOnTabSwitch: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .dismissAllModals)) { _ in
                dismiss()
            }
    }
}

extension View {
    func dismissOnTabSwitch() -> some View {
        modifier(DismissOnTabSwitch())
    }
}

extension Notification.Name {
    static let popToRoot = Notification.Name("popToRoot")
    static let dismissAllModals = Notification.Name("dismissAllModals")
}

#Preview {
    ContentView()
}
