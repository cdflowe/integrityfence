import SwiftUI
import UniformTypeIdentifiers
import PhotosUI
import EventKit

struct SettingsView: View {
    @State private var settings = AppSettings.shared
    @State private var storage = StorageManager.shared
    @State private var mileageSettings = MileageSettings.shared
    @State private var themeManager = ThemeManager.shared
    @State private var showFolderPicker = false
    @State private var showResetAlert = false
    @State private var showLogoPicker = false
    @State private var logoItem: PhotosPickerItem?
    @State private var showPriceFilePicker = false
    @State private var priceImportResult: ImportResult?
    @State private var showPriceImportSheet = false
    @State private var showImportSuccess = false
    @State private var showManagePrices = false
    @State private var trainingFileURL: IdentifiableURL?
    @State private var calendarSync = CalendarSyncManager.shared
    @State private var metaSettings = MetaMessengerSettings.shared
    @State private var msgSettings = MessagingSettings.shared
    @State private var auth = AuthManager.shared
    @State private var showCalendarPicker = false
    @State private var showMetaSetup = false
    @State private var exportDataURL: IdentifiableURL?
    @State private var showDataImportPicker = false
    @State private var dataImportResult: DataExportManager.ImportResult?
    @State private var showDataImportResult = false
    @State private var showDataImportError = false
    @State private var metaPageIDInput = ""
    @State private var metaTokenInput = ""
    @State private var metaPageNameInput = ""
    @State private var leadPINText: String
    @State private var crewPINText: String
    @State private var taxText: String
    @State private var marginText: String
    @State private var chainLaborText: String
    @State private var removalRateText: String
    @State private var crewRateText: String
    @State private var removalMarginText: String
    @State private var disposalCostText: String
    @State private var feetPerLoadText: String
    @State private var irsRateText: String
    @State private var baseProfitText: String
    @State private var selectedState: String

    init() {
        let a = AuthManager.shared
        _leadPINText = State(initialValue: a.leadPIN)
        _crewPINText = State(initialValue: a.crewPIN)
        let s = AppSettings.shared
        _taxText = State(initialValue: String(format: "%.2f", s.taxRate))
        _marginText = State(initialValue: String(format: "%.0f", s.defaultMarginPercent))
        _chainLaborText = State(initialValue: String(format: "%.2f", s.defaultChainLinkLaborRate))
        _removalRateText = State(initialValue: String(format: "%.2f", s.removalRatePerFoot))
        _crewRateText = State(initialValue: String(format: "%.2f", s.removalCrewRate))
        _removalMarginText = State(initialValue: String(format: "%.2f", s.removalMarginRate))
        _disposalCostText = State(initialValue: String(format: "%.2f", s.disposalCostPerLoad))
        _feetPerLoadText = State(initialValue: String(format: "%.0f", s.feetPerDisposalLoad))
        _irsRateText = State(initialValue: String(format: "%.3f", MileageSettings.shared.irsRate))
        _baseProfitText = State(initialValue: String(format: "%.0f", s.baseProfitMargin))
        _selectedState = State(initialValue: UserDefaults.standard.string(forKey: "selectedTaxState") ?? "")
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    AppLogoView(height: 50)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("App Settings")
                            .font(.headline)
                            .foregroundStyle(Theme.orange)
                        HStack(spacing: 4) {
                            Image(systemName: auth.currentRole == .lead ? "person.badge.key.fill" : "person.fill")
                                .font(.caption2)
                            Text(auth.currentRole == .lead ? "Admin" : "Crew")
                                .font(.caption)
                                .fontWeight(.medium)
                        }
                        .foregroundStyle(auth.currentRole == .lead ? Theme.orange : .blue)
                    }
                }
            }

            // MARK: - Settings Guide
            Section {
                NavigationLink {
                    SettingsGuideView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "book.fill")
                            .foregroundStyle(Theme.orange)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Settings Guide")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Text("How to configure each section")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            } header: {
                Label("Help", systemImage: "questionmark.circle")
            }

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: - CREW / ALL USERS SECTION
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            // MARK: - Crew PIN
            Section {
                Toggle(isOn: Binding(
                    get: { auth.crewPINEnabled },
                    set: { auth.crewPINEnabled = $0 }
                )) {
                    HStack(spacing: 8) {
                        Image(systemName: auth.crewPINEnabled ? "lock.fill" : "lock.open.fill")
                            .foregroundStyle(auth.crewPINEnabled ? .green : .secondary)
                            .font(.subheadline)
                        Text("Require Crew PIN")
                            .font(.subheadline)
                    }
                }
                .tint(.green)

                if auth.crewPINEnabled {
                    HStack {
                        Text("Crew PIN")
                            .font(.subheadline)
                        Spacer()
                        TextField("0000", text: $crewPINText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                            .font(.subheadline.monospaced())
                            .onChange(of: crewPINText) { _, newValue in
                                let filtered = String(newValue.filter { $0.isNumber }.prefix(4))
                                crewPINText = filtered
                                if filtered.count == 4 { auth.crewPIN = filtered }
                            }
                    }
                }
            } header: {
                Label("Crew Settings", systemImage: "person.fill")
            } footer: {
                Text(auth.crewPINEnabled
                     ? "Crew members must enter this PIN during setup."
                     : "Crew PIN is disabled. Crew members can access the app without a PIN.")
            }

            // MARK: - Crew Sync
            Section {
                NavigationLink {
                    CrewSyncSettingsView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.3.fill")
                            .foregroundStyle(Theme.orange)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Crew Sync")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            if CrewSyncManager.shared.isConnected {
                                HStack(spacing: 4) {
                                    Text(CrewSyncManager.shared.crewName)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 8))
                                        .foregroundStyle(.green)
                                }
                            } else {
                                Text("Connect your crew devices")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                }
            } header: {
                Label("Crew Sync", systemImage: "antenna.radiowaves.left.and.right")
            } footer: {
                Text("Sync leads, jobs, and calendar events across all your crew's devices in real time.")
            }

            // MARK: - File Storage (Crew)
            if storage.bookmarkFailed {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Storage Folder Unavailable")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            Text("Your saved storage folder could not be accessed. This can happen after an app reinstall or iOS update. Please select a folder again.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section {
                // Current storage indicator
                if storage.hasStorageFolder {
                    HStack(spacing: 12) {
                        Image(systemName: storage.isICloudStorage ? "icloud.fill" : storage.isCloudStorage ? "cloud.fill" : "folder.fill")
                            .foregroundStyle(storage.isICloudStorage ? .blue : storage.isCloudStorage ? .teal : Theme.orange)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(storage.providerName)
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            Text(storage.storagePath)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if storage.isICloudStorage {
                                Text("Syncing across your Apple devices")
                                    .font(.caption2)
                                    .foregroundStyle(.blue)
                            }
                        }
                        Spacer()
                        Button {
                            showResetAlert = true
                        } label: {
                            Text("Reset")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                } else {
                    HStack(spacing: 12) {
                        Image(systemName: "internaldrive")
                            .foregroundStyle(.secondary)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Local Storage")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Text("Files saved on this device only")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                // iCloud Drive option
                if !storage.isICloudStorage {
                    Button {
                        showFolderPicker = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "icloud.and.arrow.up")
                                .foregroundStyle(.blue)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Use iCloud Drive")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                Text("Sync photos, diagrams & receipts across devices")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .tint(.primary)
                }

                // Custom folder option
                Button {
                    showFolderPicker = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(Theme.orange)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(storage.hasStorageFolder ? "Change Storage Folder" : "Choose Custom Folder")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            Text("Google Drive, Dropbox, OneDrive, or local folder")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .tint(.primary)
            } header: {
                Label("File Storage", systemImage: "externaldrive")
            } footer: {
                Text("Select a folder in iCloud Drive to sync files across your Apple devices, or choose a folder in Google Drive, Dropbox, or OneDrive. Navigate to iCloud Drive in the folder picker to enable iCloud sync.")
            }
            .fileImporter(
                isPresented: $showFolderPicker,
                allowedContentTypes: [.folder]
            ) { result in
                if case .success(let url) = result {
                    storage.setStorageFolder(url)
                }
            }
            .alert("Reset to Local Storage?", isPresented: $showResetAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Reset", role: .destructive) { storage.clearStorageFolder() }
            } message: {
                Text("New files will be saved on your phone. Existing files in \(storage.providerName) will remain there.")
            }

            // MARK: - Maps Preference (Crew)
            Section {
                Picker(selection: Binding(
                    get: { settings.preferredMaps },
                    set: { settings.preferredMaps = $0 }
                )) {
                    ForEach(PreferredMaps.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "map.fill")
                            .foregroundStyle(.blue)
                            .font(.title3)
                        Text("Maps App")
                            .font(.subheadline)
                            .fontWeight(.medium)
                    }
                }
            } header: {
                Label("Navigation", systemImage: "location.fill")
            } footer: {
                Text("Choose which maps app opens when you tap an address.")
            }

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: - ADMIN SECTION
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            if auth.currentRole == .lead {

            // MARK: - Admin PIN
            Section {
                HStack {
                    Text("Admin PIN")
                        .font(.subheadline)
                    Spacer()
                    TextField("0000", text: $leadPINText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                        .font(.subheadline.monospaced())
                        .onChange(of: leadPINText) { _, newValue in
                            let filtered = String(newValue.filter { $0.isNumber }.prefix(4))
                            leadPINText = filtered
                            if filtered.count == 4 { auth.leadPIN = filtered }
                        }
                }
            } header: {
                Label("Admin Settings", systemImage: "person.badge.key.fill")
            } footer: {
                Text("Change the Admin PIN used to unlock full access from the menu.")
            }

            // MARK: - Company Info
            Section {
                HStack {
                    Text("Company Name")
                        .font(.subheadline)
                    Spacer()
                    TextField("Your Company", text: Binding(
                        get: { AppSettings.shared.companyName },
                        set: { AppSettings.shared.companyName = $0 }
                    ))
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 200)
                }
                HStack {
                    Text("Tagline")
                        .font(.subheadline)
                    Spacer()
                    TextField("Optional tagline", text: Binding(
                        get: { AppSettings.shared.companyTagline },
                        set: { AppSettings.shared.companyTagline = $0 }
                    ))
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 200)
                }
            } header: {
                Label("Company Info", systemImage: "building.2")
            } footer: {
                Text("Your company name appears on estimates, PDFs, and messages.")
            }

            // MARK: - Configuration (Admin)
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Accent Color")
                        .font(.subheadline)
                        .fontWeight(.medium)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            colorPreset("Orange", Color(red: 0.93, green: 0.55, blue: 0.14))
                            colorPreset("Blue", .blue)
                            colorPreset("Green", .green)
                            colorPreset("Red", .red)
                            colorPreset("Purple", .purple)
                            colorPreset("Teal", .teal)
                        }
                    }
                    HStack {
                        Text("Custom")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        ColorPicker("", selection: Binding(
                            get: { themeManager.accentColor },
                            set: { themeManager.accentColor = $0 }
                        ))
                        .labelsHidden()
                    }
                }

                HStack {
                    Text("Company Logo")
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Spacer()
                    if themeManager.customLogoData != nil {
                        Image(uiImage: themeManager.customLogo!)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 30)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    PhotosPicker(selection: $logoItem, matching: .images) {
                        Text(themeManager.customLogoData != nil ? "Change" : "Upload")
                            .font(.caption)
                            .foregroundStyle(Theme.orange)
                    }
                }

                if themeManager.customLogoData != nil || themeManager.accentColor != Color(red: 0.93, green: 0.55, blue: 0.14) {
                    HStack {
                        if themeManager.accentColor != Color(red: 0.93, green: 0.55, blue: 0.14) {
                            Button("Reset Color") {
                                themeManager.resetColor()
                            }
                            .font(.caption)
                            .foregroundStyle(.red)
                        }
                        Spacer()
                        if themeManager.customLogoData != nil {
                            Button("Reset Logo") {
                                themeManager.resetLogo()
                            }
                            .font(.caption)
                            .foregroundStyle(.red)
                        }
                    }
                }
            } header: {
                Label("Branding", systemImage: "paintbrush")
            } footer: {
                Text("Customize the app accent color and upload your company logo.")
            }
            .onChange(of: logoItem) { _, newItem in
                if let newItem {
                    Task {
                        if let data = try? await newItem.loadTransferable(type: Data.self) {
                            themeManager.customLogoData = data
                        }
                    }
                }
            }

            // MARK: - Calendar Sync
            Section {
                if calendarSync.isAuthorized {
                    // Connected status with provider info
                    HStack(spacing: 12) {
                        Image(systemName: "calendar.badge.checkmark")
                            .foregroundStyle(calendarSync.selectedProvider.color)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(calendarSync.selectedProvider.rawValue)
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.green)
                            }
                            if let cal = calendarSync.selectedCalendar {
                                Text(cal.title)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }

                    // Connected providers badges
                    if calendarSync.connectedProviders.count > 1 {
                        HStack(spacing: 8) {
                            Text("Connected")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            ForEach(calendarSync.connectedProviders, id: \.rawValue) { provider in
                                HStack(spacing: 4) {
                                    Image(systemName: provider.icon)
                                        .font(.system(size: 10))
                                    Text(provider.rawValue.replacingOccurrences(of: " Calendar", with: ""))
                                        .font(.system(size: 10, weight: .medium))
                                }
                                .foregroundStyle(provider.color)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(provider.color.opacity(0.12))
                                .clipShape(Capsule())
                            }
                        }
                    }

                    Button {
                        showCalendarPicker = true
                    } label: {
                        HStack {
                            Text("Change Calendar")
                                .font(.subheadline)
                            Spacer()
                            Text(calendarSync.selectedCalendar?.title ?? "Default")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(.primary)

                    if let lastSync = calendarSync.lastSyncDate {
                        HStack {
                            Text("Last Synced")
                                .font(.subheadline)
                            Spacer()
                            Text(lastSync.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Button {
                        Task { await calendarSync.requestAccess() }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "calendar.badge.plus")
                                .foregroundStyle(Theme.orange)
                                .font(.title3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Connect Calendar")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.primary)
                                Text("Sync with Google Calendar, Outlook, or iCloud")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.right.circle.fill")
                                .foregroundStyle(Theme.orange)
                        }
                    }
                }

                if let error = calendarSync.errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.caption)
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            } header: {
                Label("Calendar Sync", systemImage: "calendar")
            } footer: {
                Text("Add your Google or Outlook account in iOS Settings > Calendar > Accounts to sync. Leads with scheduled dates will sync automatically to the selected calendar.")
            }

            // MARK: - Lead Response Time
            Section {
                Picker(selection: Binding(
                    get: { settings.leadResponseTimeHours },
                    set: { settings.leadResponseTimeHours = $0 }
                )) {
                    Text("30 Minutes").tag(0.5)
                    Text("1 Hour").tag(1.0)
                    Text("2 Hours").tag(2.0)
                    Text("4 Hours").tag(4.0)
                    Text("8 Hours").tag(8.0)
                    Text("12 Hours").tag(12.0)
                    Text("24 Hours").tag(24.0)
                    Text("48 Hours").tag(48.0)
                    Text("72 Hours").tag(72.0)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(.red)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Lead Response Time")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Text(leadResponseLabel)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Label("Lead Alerts", systemImage: "bell.fill")
            } footer: {
                Text("A badge will appear on leads that haven't received an estimate within this time. Overdue leads are highlighted in red on the New Leads page and show a badge on the Home tab.")
            }

            // MARK: - Meta Messenger
            Section {
                if metaSettings.isConnected {
                    HStack(spacing: 12) {
                        Image(systemName: "message.fill")
                            .foregroundStyle(Color(red: 0.0, green: 0.47, blue: 1.0))
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text("Meta Messenger")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.green)
                            }
                            if !metaSettings.pageName.isEmpty {
                                Text(metaSettings.pageName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }

                    Toggle("Auto-Import Leads", isOn: Binding(
                        get: { metaSettings.autoImport },
                        set: { metaSettings.autoImport = $0 }
                    ))
                    .font(.subheadline)
                    .tint(Theme.orange)

                    if let lastSync = metaSettings.lastSyncDate {
                        HStack {
                            Text("Last Synced")
                                .font(.subheadline)
                            Spacer()
                            Text(lastSync.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button(role: .destructive) {
                        metaSettings.disconnect()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Disconnect")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Spacer()
                        }
                    }
                } else {
                    Button {
                        metaPageIDInput = metaSettings.pageID
                        metaTokenInput = metaSettings.accessToken
                        metaPageNameInput = metaSettings.pageName
                        showMetaSetup = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "message.badge.waveform.fill")
                                .foregroundStyle(Color(red: 0.0, green: 0.47, blue: 1.0))
                                .font(.title3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Connect Meta Messenger")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.primary)
                                Text("Import leads from Facebook Messenger")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.right.circle.fill")
                                .foregroundStyle(Color(red: 0.0, green: 0.47, blue: 1.0))
                        }
                    }
                }
            } header: {
                Label("Meta Messenger", systemImage: "message.fill")
            } footer: {
                Text("Connect your Facebook Business Page to automatically import leads from Messenger conversations into the Leads tab.")
            }

            // MARK: - Training File
            Section {
                Button {
                    if let bundlePath = Bundle.main.url(forResource: "Integrity_Fence_Training_File", withExtension: "xlsx") {
                        let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("Integrity_Fence_Training_File.xlsx")
                        try? FileManager.default.removeItem(at: tmpURL)
                        try? FileManager.default.copyItem(at: bundlePath, to: tmpURL)
                        trainingFileURL = IdentifiableURL(url: tmpURL)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "doc.text.fill")
                            .foregroundStyle(Theme.orange)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Training File")
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .foregroundStyle(.primary)
                            Text("Download the pricing template with instructions")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(Theme.orange)
                    }
                }

                Button {
                    showManagePrices = true
                } label: {
                    let hasUploads = !UploadedDocStore.shared.priceLists.isEmpty
                    HStack(spacing: 12) {
                        Image(systemName: hasUploads ? "square.and.arrow.up.fill" : "square.and.arrow.down.fill")
                            .foregroundStyle(hasUploads ? .green : Theme.orange)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Manage/Upload Price Training File")
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .foregroundStyle(.primary)
                            Text(hasUploads ? "Upload, view, or delete price lists" : "Upload your completed training file")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: hasUploads ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                            .foregroundStyle(hasUploads ? .green : Theme.orange)
                    }
                }
            } header: {
                Label("Pricing Template", systemImage: "doc.badge.gearshape")
            } footer: {
                Text("Download the training file, fill in your prices in Excel, then upload it back to update all pricing in the app.")
            }

            // MARK: - Custom Fence Types
            Section {
                NavigationLink {
                    CustomFenceTypeSettingsView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "square.dashed")
                            .foregroundStyle(.purple)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Document Fence Types")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            let count = CustomFenceTypeStore.shared.types.count
                            Text(count > 0 ? "\(count) fence type\(count == 1 ? "" : "s") from price sheet" : "Upload a price sheet with fence type definitions")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            } header: {
                Label("Fence Types", systemImage: "square.stack.3d.up")
            } footer: {
                Text("Fence types defined in your uploaded price sheet (vinyl, composite, aluminum, etc.). Types and prices are linked to the price document.")
            }

            // MARK: - Mileage
            Section {
                SettingsRow(label: "IRS Rate ($/mile)", text: $irsRateText) {
                    mileageSettings.irsRate = Double(irsRateText) ?? 0.67
                }

                let store = MileageStore.shared
                HStack {
                    Text("This Year")
                        .font(.subheadline)
                    Spacer()
                    Text("\(String(format: "%.1f", store.currentYearMiles)) mi")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("Tax Deduction")
                        .font(.subheadline)
                    Spacer()
                    Text("$\(String(format: "%.2f", store.currentYearDeduction))")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(.green)
                }
                HStack {
                    Text("Total Trips")
                        .font(.subheadline)
                    Spacer()
                    Text("\(store.currentYearTrips.count)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Label("Mileage", systemImage: "car.fill")
            } footer: {
                Text("The IRS standard mileage rate for 2024 is $0.67/mile. Adjust if the rate changes. Mileage is tracked via GPS when you Check In from the Home screen.")
            }

            Section {
                Picker("State", selection: $selectedState) {
                    Text("Select State").tag("")
                    ForEach(StateSalesTax.allStates, id: \.abbreviation) { state in
                        HStack {
                            Text(state.name)
                            Spacer()
                            Text("\(String(format: "%.2f", state.rate))%")
                                .foregroundStyle(.secondary)
                        }
                        .tag(state.abbreviation)
                    }
                }
                .onChange(of: selectedState) { _, newValue in
                    UserDefaults.standard.set(newValue, forKey: "selectedTaxState")
                    if let state = StateSalesTax.allStates.first(where: { $0.abbreviation == newValue }) {
                        settings.taxRate = state.rate
                        taxText = String(format: "%.2f", state.rate)
                        settings.save()
                    }
                }

                SettingsRow(label: "Sales Tax Rate (%)", text: $taxText) {
                    settings.taxRate = Double(taxText) ?? 9.75
                    settings.save()
                }
            } header: {
                Label("Tax", systemImage: "percent")
            } footer: {
                if selectedState.isEmpty {
                    Text("Select a state to auto-fill the sales tax rate, or enter a custom rate manually.")
                } else if let state = StateSalesTax.allStates.first(where: { $0.abbreviation == selectedState }) {
                    Text("\(state.name) base state sales tax: \(String(format: "%.2f", state.rate))%. You can adjust for local rates.")
                }
            }

            Section {
                SettingsRow(label: "Default Margin (%)", text: $marginText) {
                    settings.defaultMarginPercent = Double(marginText) ?? 30.0
                    settings.save()
                }
                SettingsRow(label: "Base Profit Margin (%)", text: $baseProfitText) {
                    settings.baseProfitMargin = Double(baseProfitText) ?? 20.0
                    settings.save()
                }
            } header: {
                Text("Margins")
            } footer: {
                Text("Base Profit Margin is the minimum acceptable profit. Labor = Profit. Bids below this threshold are flagged red.")
            }

            Section("Labor Rates") {
                SettingsRow(label: "Chain Link ($/ft)", text: $chainLaborText) {
                    settings.defaultChainLinkLaborRate = Double(chainLaborText) ?? 4.00
                    settings.save()
                }
                HStack {
                    Text("Wood labor rates")
                        .font(.subheadline)
                    Spacer()
                    Text("Per style")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Removal") {
                SettingsRow(label: "Removal Rate ($/ft)", text: $removalRateText) {
                    settings.removalRatePerFoot = Double(removalRateText) ?? 3.00
                    settings.save()
                }
                SettingsRow(label: "Crew Payout ($/ft)", text: $crewRateText) {
                    settings.removalCrewRate = Double(crewRateText) ?? 2.00
                    settings.save()
                }
                SettingsRow(label: "Company Margin ($/ft)", text: $removalMarginText) {
                    settings.removalMarginRate = Double(removalMarginText) ?? 1.00
                    settings.save()
                }
            }

            Section("Disposal") {
                SettingsRow(label: "Cost Per Load ($)", text: $disposalCostText) {
                    settings.disposalCostPerLoad = Double(disposalCostText) ?? 150.00
                    settings.save()
                }
                SettingsRow(label: "Feet Per Load", text: $feetPerLoadText) {
                    settings.feetPerDisposalLoad = Double(feetPerLoadText) ?? 200.0
                    settings.save()
                }
            }

            // MARK: - Data Backup & Restore
            Section {
                Button {
                    if let url = DataExportManager.exportAll() {
                        exportDataURL = IdentifiableURL(url: url)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "square.and.arrow.up.fill")
                            .foregroundStyle(.blue)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Export All Data")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Text("Backup leads, bids, customers, prices, and settings")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }

                Button {
                    showDataImportPicker = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "square.and.arrow.down.fill")
                            .foregroundStyle(.green)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Import Previous Data")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Text("Restore from an exported backup file")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            } header: {
                Label("Data Backup & Restore", systemImage: "externaldrive.badge.timemachine")
            } footer: {
                Text("Export or import app data as a JSON file. Import merges new records — existing data is not overwritten or duplicated.")
            }

            } // end admin-only sections
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(item: $exportDataURL) { item in
            ShareSheet(items: [item.url])
        }
        .sheet(item: $trainingFileURL) { item in
            ShareSheet(items: [item.url])
        }
        .fileImporter(
            isPresented: $showDataImportPicker,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                if let importResult = DataExportManager.importAll(from: url) {
                    dataImportResult = importResult
                    showDataImportResult = true
                } else {
                    showDataImportError = true
                }
            case .failure:
                showDataImportError = true
            }
        }
        .alert("Data Imported", isPresented: $showDataImportResult) {
            Button("OK") { }
        } message: {
            if let r = dataImportResult {
                Text(r.summary)
            }
        }
        .alert("Import Failed", isPresented: $showDataImportError) {
            Button("OK") { }
        } message: {
            Text("Could not read the backup file. Make sure it's a valid IntegrityFence export (.json).")
        }
        .sheet(isPresented: $showManagePrices) {
            ManagePriceUploadSheet(
                docStore: UploadedDocStore.shared,
                priceStore: PriceStore.shared,
                onPricesApplied: {
                    showImportSuccess = true
                }
            )
        }
        .alert("Prices Updated", isPresented: $showImportSuccess) {
            Button("OK") { }
        } message: {
            Text("All prices have been updated from the training file. Go to the Prices tab to verify.")
        }
        .keyboardDismissButton()
        .sheet(isPresented: $showCalendarPicker) {
            CalendarPickerSheet()
        }
        .sheet(isPresented: $showMetaSetup) {
            MetaSetupSheet(metaSettings: metaSettings)
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: showManagePrices) { _, showing in
            if !showing && UploadedDocStore.shared.priceLists.isEmpty {
                PriceStore.shared.resetAllPrices()
                CustomFenceTypeStore.shared.deleteAll()
            }
        }
    }

    private var leadResponseLabel: String {
        let hours = settings.leadResponseTimeHours
        if hours < 1 { return "Currently: \(Int(hours * 60)) minutes" }
        if hours == 1 { return "Currently: 1 hour" }
        if hours < 24 { return "Currently: \(Int(hours)) hours" }
        if hours == 24 { return "Currently: 24 hours" }
        let days = Int(hours / 24)
        return "Currently: \(days) day\(days == 1 ? "" : "s")"
    }

    @ViewBuilder
    private func colorPreset(_ name: String, _ color: Color) -> some View {
        Button {
            themeManager.accentColor = color
        } label: {
            VStack(spacing: 4) {
                Circle()
                    .fill(color)
                    .frame(width: 30, height: 30)
                    .overlay {
                        if themeManager.accentColor == color {
                            Image(systemName: "checkmark")
                                .font(.caption2)
                                .fontWeight(.bold)
                                .foregroundStyle(.white)
                        }
                    }
                Text(name)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct SettingsRow: View {
    let label: String
    @Binding var text: String
    let onCommit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            Text(label)
                .font(.subheadline)
            Spacer()
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
                .font(.subheadline)
                .focused($focused)
                .onChange(of: focused) { _, isFocused in
                    if !isFocused { onCommit() }
                }
        }
    }
}

// MARK: - Calendar Picker Sheet

struct CalendarPickerSheet: View {
    @State private var calendarSync = CalendarSyncManager.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(calendarSync.groupedCalendars, id: \.provider.rawValue) { group in
                    Section {
                        ForEach(group.calendars, id: \.calendarIdentifier) { cal in
                            calendarRow(cal)
                        }
                    } header: {
                        HStack(spacing: 6) {
                            Image(systemName: group.provider.icon)
                                .font(.system(size: 12))
                                .foregroundStyle(group.provider.color)
                            Text(group.provider.rawValue)
                        }
                    }
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Don't see your calendar?")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text("Add your Google or Outlook account in:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Settings → Calendar → Accounts", systemImage: "gear")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            HStack {
                                Spacer()
                                Text("Open Settings")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                Spacer()
                            }
                        }
                        .tint(Theme.orange)
                        .padding(.top, 4)
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("Select Calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func calendarRow(_ cal: EKCalendar) -> some View {
        let isSelected = cal.calendarIdentifier == calendarSync.selectedCalendarIdentifier
        let provider = calendarSync.provider(for: cal)
        Button {
            calendarSync.selectCalendar(cal)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(Color(cgColor: cal.cgColor))
                    .frame(width: 12, height: 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(cal.title)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Text(cal.source.title)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(provider.color)
                        .fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Meta Setup Sheet

struct MetaSetupSheet: View {
    @Bindable var metaSettings: MetaMessengerSettings
    @Environment(\.dismiss) private var dismiss
    @State private var pageName = ""
    @State private var pageID = ""
    @State private var accessToken = ""
    @State private var step = 1

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Image(systemName: "message.fill")
                            .font(.system(size: 36))
                            .foregroundStyle(Color(red: 0.0, green: 0.47, blue: 1.0))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Connect Meta Messenger")
                                .font(.headline)
                            Text("Import leads from your Facebook Business Page")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 8)
                }

                Section("Step 1: Business Page Info") {
                    TextField("Business Page Name", text: $pageName)
                    TextField("Page ID", text: $pageID)
                        .keyboardType(.numberPad)
                }

                Section("Step 2: Access Token") {
                    TextField("Page Access Token", text: $accessToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("How to get your token:")
                            .font(.caption)
                            .fontWeight(.semibold)

                        VStack(alignment: .leading, spacing: 4) {
                            stepText("1. Go to developers.facebook.com")
                            stepText("2. Create or select your app")
                            stepText("3. Add Messenger product")
                            stepText("4. Generate a Page Access Token")
                            stepText("5. Copy and paste the token above")
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Button {
                        metaSettings.pageName = pageName
                        metaSettings.pageID = pageID
                        metaSettings.accessToken = accessToken
                        metaSettings.isConnected = true
                        dismiss()
                    } label: {
                        HStack {
                            Spacer()
                            Image(systemName: "link")
                                .foregroundStyle(.white)
                            Text("Connect")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(canConnect ? Color(red: 0.0, green: 0.47, blue: 1.0) : Color.gray)
                    .disabled(!canConnect)
                }
            }
            .navigationTitle("Meta Setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private var canConnect: Bool {
        !pageName.trimmingCharacters(in: .whitespaces).isEmpty &&
        !pageID.trimmingCharacters(in: .whitespaces).isEmpty &&
        !accessToken.trimmingCharacters(in: .whitespaces).isEmpty
    }

    @ViewBuilder
    private func stepText(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(.secondary)
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
}
