import SwiftUI
import UniformTypeIdentifiers

// MARK: - Crew Sync Settings View

struct CrewSyncSettingsView: View {
    @State private var sync = CrewSyncManager.shared
    @State private var crewNameInput = ""
    @State private var inviteCodeInput = ""
    @State private var showCreateCrew = false
    @State private var showJoinCrew = false
    @State private var showLeaveAlert = false
    @State private var showDisconnectAlert = false
    @State private var showPlistImporter = false
    @State private var plistImportSuccess = false
    @State private var plistImportError = false
    @State private var isWorking = false
    @State private var showCopied = false
    @State private var expandedCrewID: String?
    @State private var showAddMemberSheet = false
    @State private var addMemberTargetCrewID: String?
    @State private var otherCrewMembers: [String: [CrewMember]] = [:]
    @State private var memberToRemove: CrewMember?
    @State private var removeFromCrewID: String?
    @State private var showRemoveMemberAlert = false
    @FocusState private var focusedField: CrewField?

    enum CrewField {
        case crewName, inviteCode
    }

    var body: some View {
        List {
            if !sync.isFirebaseReady {
                firebaseNotReadySection
            } else if sync.joinedCrews.isEmpty {
                notConnectedSections
            } else {
                connectedSections
                joinAdditionalCrewSection
            }

            // Disconnect — always visible when Firebase has been configured
            if sync.isFirebaseReady || !sync.joinedCrews.isEmpty {
                Section {
                    Button(role: .destructive) {
                        showDisconnectAlert = true
                    } label: {
                        HStack {
                            Spacer()
                            HStack(spacing: 6) {
                                Image(systemName: "wifi.slash")
                                Text("Disconnect from Firebase")
                                    .fontWeight(.medium)
                            }
                            Spacer()
                        }
                    }
                } footer: {
                    Text("Stops all sync, removes all crew connections, and disconnects from Firebase. Local data is kept.")
                }
            }
        }
        .navigationTitle("Crew Sync")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Cancel") {
                    focusedField = nil
                    withAnimation {
                        if showCreateCrew {
                            showCreateCrew = false
                            crewNameInput = ""
                        }
                        if showJoinCrew {
                            showJoinCrew = false
                            inviteCodeInput = ""
                        }
                    }
                }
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
        .fileImporter(
            isPresented: $showPlistImporter,
            allowedContentTypes: [.propertyList, .xml, .data]
        ) { result in
            if case .success(let url) = result {
                if FirebaseConfigStore.importPlist(from: url) {
                    plistImportSuccess = true
                } else {
                    plistImportError = true
                }
            }
        }
        .alert("Config Imported!", isPresented: $plistImportSuccess) {
            Button("Connect Now") {
                if FirebaseConfigStore.configureFirebase() {
                    sync.reconnect()
                }
            }
            Button("Later", role: .cancel) {}
        } message: {
            Text("Firebase configuration imported successfully. Connect now to start syncing, or connect later from this screen.")
        }
        .alert("Import Failed", isPresented: $plistImportError) {
            Button("OK") {}
        } message: {
            Text("Could not read the plist file. Make sure you selected a valid GoogleService-Info.plist downloaded from Firebase Console.")
        }
        .alert("Disconnect from Firebase?", isPresented: $showDisconnectAlert) {
            Button("Disconnect", role: .destructive) {
                sync.disconnect()
            }
            Button("Disconnect & Remove Config", role: .destructive) {
                sync.disconnect()
                FirebaseConfigStore.removeConfig()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Disconnect keeps the Firebase config so you can reconnect later. Remove Config also deletes the imported plist so you'll need to import it again.")
        }
        .alert("Leave Crew?", isPresented: $showLeaveAlert) {
            Button("Leave", role: .destructive) {
                Task {
                    isWorking = true
                    try? await sync.leaveCrew()
                    isWorking = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You will stop receiving updates from this crew. Your local data will be kept.")
        }
        .alert("Remove Member?", isPresented: $showRemoveMemberAlert) {
            Button("Remove", role: .destructive) {
                if let member = memberToRemove, let crewID = removeFromCrewID {
                    Task {
                        isWorking = true
                        try? await sync.removeMember(member.id, fromCrewID: crewID)
                        isWorking = false
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Remove \(memberToRemove?.name ?? "this member") from the crew? They will no longer receive synced data.")
        }
        .sheet(isPresented: $showAddMemberSheet) {
            AddMemberFromOtherCrewSheet(
                targetCrewID: addMemberTargetCrewID ?? "",
                otherCrewMembers: otherCrewMembers
            )
        }
    }

    // MARK: - Connected State

    @ViewBuilder
    private var connectedSections: some View {
        // Your Crews — each crew is tappable and expands to show details
        Section {
            ForEach(Array(sync.joinedCrews.enumerated()), id: \.element.id) { index, crew in
                VStack(spacing: 0) {
                    // Crew row header — tap to expand/collapse
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            if expandedCrewID == crew.id {
                                expandedCrewID = nil
                            } else {
                                expandedCrewID = crew.id
                                sync.setActiveCrew(index: index)
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.3.fill")
                                .foregroundStyle(crew.id == sync.activeCrew?.id ? Theme.orange : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(crew.name)
                                    .font(.subheadline)
                                    .fontWeight(crew.id == sync.activeCrew?.id ? .semibold : .regular)
                                HStack(spacing: 6) {
                                    Text(crew.role == "lead" ? "Admin" : "Crew")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text("•")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text("\(sync.members.count) member\(sync.members.count == 1 ? "" : "s")")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(expandedCrewID == crew.id ? 90 : 0))
                        }
                    }
                    .buttonStyle(.plain)

                    // Expandable detail section
                    if expandedCrewID == crew.id {
                        VStack(spacing: 0) {
                            Divider()
                                .padding(.vertical, 10)

                            // Invite Code (tap to copy)
                            Button {
                                UIPasteboard.general.string = sync.inviteCode
                                withAnimation { showCopied = true }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                    withAnimation { showCopied = false }
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Invite Code")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text(sync.inviteCode)
                                            .font(.system(.title3, design: .monospaced))
                                            .fontWeight(.bold)
                                            .foregroundStyle(Theme.orange)
                                    }
                                    Spacer()
                                    if showCopied {
                                        Label("Copied!", systemImage: "checkmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(.green)
                                    } else {
                                        Image(systemName: "doc.on.doc")
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .padding(.bottom, 10)

                            // Share invite
                            ShareLink(item: "Join my \(CompanyInfo.name) crew! Use code: \(sync.inviteCode)", subject: Text("Join \(CompanyInfo.name) Crew")) {
                                Label("Share Invite Code", systemImage: "square.and.arrow.up")
                                    .font(.subheadline)
                            }
                            .padding(.bottom, 10)

                            // Members list
                            Divider()
                                .padding(.bottom, 10)

                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Members")
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.secondary)
                                        .textCase(.uppercase)
                                    Spacer()
                                    // Add member button (admin only, and only if in multiple crews)
                                    if crew.role == "lead" && sync.joinedCrews.count > 1 {
                                        Button {
                                            addMemberTargetCrewID = crew.id
                                            Task {
                                                otherCrewMembers = await sync.fetchMembersFromOtherCrews(excludingCrewID: crew.id)
                                                showAddMemberSheet = true
                                            }
                                        } label: {
                                            Image(systemName: "person.badge.plus")
                                                .font(.subheadline)
                                                .foregroundStyle(Theme.orange)
                                        }
                                    }
                                }

                                ForEach(sync.members) { member in
                                    HStack(spacing: 12) {
                                        Image(systemName: member.role == "lead" ? "person.badge.key.fill" : "person.fill")
                                            .foregroundStyle(member.role == "lead" ? Theme.orange : .blue)
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(member.name)
                                                    .font(.subheadline)
                                                if member.id == sync.deviceID {
                                                    Text("You")
                                                        .font(.system(size: 9, weight: .semibold))
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1)
                                                        .background(Theme.orange.opacity(0.2))
                                                        .foregroundStyle(Theme.orange)
                                                        .clipShape(Capsule())
                                                }
                                            }
                                            Text(member.role == "lead" ? "Admin" : "Crew")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()

                                        // Remove member button (admin only, can't remove self)
                                        if crew.role == "lead" && member.id != sync.deviceID {
                                            Button {
                                                memberToRemove = member
                                                removeFromCrewID = crew.id
                                                showRemoveMemberAlert = true
                                            } label: {
                                                Image(systemName: "minus.circle.fill")
                                                    .font(.subheadline)
                                                    .foregroundStyle(.red.opacity(0.7))
                                            }
                                            .buttonStyle(.plain)
                                        }

                                        Circle()
                                            .fill(member.isOnline ? .green : .gray.opacity(0.4))
                                            .frame(width: 8, height: 8)
                                    }
                                }
                            }
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
        } header: {
            Text("Your Crews")
        } footer: {
            Text("Tap a crew to see details. Leads sync to all crews automatically.")
        }

        // Sync Controls
        Section {
            Toggle("Auto-Sync Leads & Jobs", isOn: Binding(
                get: { sync.syncEnabled },
                set: { sync.syncEnabled = $0 }
            ))
            .tint(Theme.orange)

            Button {
                Task {
                    await sync.syncAllLeadsToCloud()
                }
            } label: {
                HStack {
                    Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline)
                    Spacer()
                    if sync.isSyncing {
                        ProgressView()
                    } else if let date = sync.lastSyncDate {
                        Text(date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(sync.isSyncing)

            NavigationLink {
                CrewMessageSheet()
            } label: {
                Label("Message Crew", systemImage: "bubble.left.fill")
                    .font(.subheadline)
            }
        } header: {
            Text("Sync")
        }

        // Device Settings
        Section {
            HStack {
                Text("Device Name")
                    .font(.subheadline)
                Spacer()
                TextField("My iPhone", text: Binding(
                    get: { sync.deviceName },
                    set: { sync.deviceName = $0 }
                ))
                .multilineTextAlignment(.trailing)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        } header: {
            Text("This Device")
        }

        // Leave Crew / Disconnect
        Section {
            Button(role: .destructive) {
                showLeaveAlert = true
            } label: {
                HStack {
                    Spacer()
                    Text("Leave Crew")
                        .fontWeight(.medium)
                    Spacer()
                }
            }

            Button(role: .destructive) {
                showDisconnectAlert = true
            } label: {
                HStack {
                    Spacer()
                    HStack(spacing: 6) {
                        Image(systemName: "wifi.slash")
                        Text("Disconnect from Firebase")
                            .fontWeight(.medium)
                    }
                    Spacer()
                }
            }
        } footer: {
            Text("Leave Crew removes you from one crew. Disconnect stops all Firebase sync and clears all crew data from this device.")
        }

        // Error display
        if let error = sync.errorMessage {
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    // MARK: - Join Additional Crew

    @ViewBuilder
    private var joinAdditionalCrewSection: some View {
        Section {
            if showJoinCrew {
                TextField("Enter Invite Code (e.g. IF-ABC123)", text: $inviteCodeInput)
                    .font(.subheadline)
                    .textInputAutocapitalization(.characters)
                    .focused($focusedField, equals: .inviteCode)

                Button {
                    Task {
                        focusedField = nil
                        isWorking = true
                        do {
                            try await sync.joinCrew(code: inviteCodeInput)
                            inviteCodeInput = ""
                            showJoinCrew = false
                        } catch {
                            sync.errorMessage = error.localizedDescription
                        }
                        isWorking = false
                    }
                } label: {
                    HStack {
                        Spacer()
                        if isWorking {
                            ProgressView()
                        } else {
                            Text("Join Crew")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(inviteCodeInput.isEmpty ? Color.gray : Theme.orange)
                .disabled(inviteCodeInput.isEmpty || isWorking)
            } else if showCreateCrew {
                TextField("Crew Name (e.g. My Fence Co)", text: $crewNameInput)
                    .font(.subheadline)
                    .focused($focusedField, equals: .crewName)

                Button {
                    Task {
                        focusedField = nil
                        isWorking = true
                        do {
                            try await sync.createCrew(name: crewNameInput)
                            crewNameInput = ""
                            showCreateCrew = false
                        } catch {
                            sync.errorMessage = error.localizedDescription
                        }
                        isWorking = false
                    }
                } label: {
                    HStack {
                        Spacer()
                        if isWorking {
                            ProgressView()
                        } else {
                            Text("Create Crew")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(crewNameInput.isEmpty ? Color.gray : Theme.orange)
                .disabled(crewNameInput.isEmpty || isWorking)
            } else {
                Button {
                    withAnimation { showJoinCrew = true }
                    focusedField = .inviteCode
                } label: {
                    Label("Join Another Crew", systemImage: "person.badge.plus")
                        .font(.subheadline)
                        .foregroundStyle(Theme.orange)
                }

                Button {
                    withAnimation { showCreateCrew = true }
                    focusedField = .crewName
                } label: {
                    Label("Create Another Crew", systemImage: "plus.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.orange)
                }
            }
        } header: {
            Text("Add Crew")
        }
    }

    // MARK: - Not Connected State

    @ViewBuilder
    private var notConnectedSections: some View {
        Section {
            VStack(spacing: 16) {
                Image(systemName: "person.3.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.orange)

                Text("Connect Your Crew")
                    .font(.title3)
                    .fontWeight(.bold)

                Text("Create a crew to sync leads, jobs, and calendar events across all your team's devices in real time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }

        // Create Crew
        Section {
            if showCreateCrew {
                TextField("Crew Name (e.g. My Fence Co)", text: $crewNameInput)
                    .font(.subheadline)
                    .focused($focusedField, equals: .crewName)

                Button {
                    Task {
                        focusedField = nil
                        isWorking = true
                        do {
                            try await sync.createCrew(name: crewNameInput)
                        } catch {
                            sync.errorMessage = error.localizedDescription
                        }
                        isWorking = false
                    }
                } label: {
                    HStack {
                        Spacer()
                        if isWorking {
                            ProgressView()
                        } else {
                            Text("Create Crew")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(crewNameInput.isEmpty ? Color.gray : Theme.orange)
                .disabled(crewNameInput.isEmpty || isWorking)
            } else {
                Button {
                    withAnimation { showCreateCrew = true }
                    focusedField = .crewName
                } label: {
                    Label("Create a New Crew", systemImage: "plus.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.orange)
                }
            }
        } header: {
            Text("Start a Crew")
        } footer: {
            Text("As the admin, you'll get an invite code to share with your crew members.")
        }

        // Join Crew
        Section {
            if showJoinCrew {
                TextField("Enter Invite Code (e.g. IF-ABC123)", text: $inviteCodeInput)
                    .font(.subheadline)
                    .textInputAutocapitalization(.characters)
                    .focused($focusedField, equals: .inviteCode)

                Button {
                    Task {
                        focusedField = nil
                        isWorking = true
                        do {
                            try await sync.joinCrew(code: inviteCodeInput)
                        } catch {
                            sync.errorMessage = error.localizedDescription
                        }
                        isWorking = false
                    }
                } label: {
                    HStack {
                        Spacer()
                        if isWorking {
                            ProgressView()
                        } else {
                            Text("Join Crew")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(inviteCodeInput.isEmpty ? Color.gray : Theme.orange)
                .disabled(inviteCodeInput.isEmpty || isWorking)
            } else {
                Button {
                    withAnimation { showJoinCrew = true }
                    focusedField = .inviteCode
                } label: {
                    Label("Join an Existing Crew", systemImage: "person.badge.plus")
                        .font(.subheadline)
                        .foregroundStyle(Theme.orange)
                }
            }
        } header: {
            Text("Join a Crew")
        } footer: {
            Text("Ask your crew admin for the invite code.")
        }

        // Error display
        if let error = sync.errorMessage {
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    // MARK: - Firebase Not Ready

    @ViewBuilder
    private var firebaseNotReadySection: some View {
        if UserDefaults.standard.bool(forKey: "crew_disconnected") {
            // User explicitly disconnected — show reconnect option
            Section {
                VStack(spacing: 16) {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 48))
                        .foregroundStyle(.secondary)

                    Text("Firebase Disconnected")
                        .font(.title3)
                        .fontWeight(.bold)

                    Text("You disconnected from Firebase. Your local data is safe. Tap below to reconnect.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button {
                        sync.reconnect()
                    } label: {
                        HStack {
                            Spacer()
                            Image(systemName: "wifi")
                                .foregroundStyle(.white)
                            Text("Reconnect to Firebase")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 12)
                        .background(Theme.orange)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
        } else {
            // Firebase not configured — show setup + import
            Section {
                VStack(spacing: 16) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(Theme.orange)

                    Text("Connect to Firebase")
                        .font(.title3)
                        .fontWeight(.bold)

                    Text("Set up a Firebase project, then import the config file to enable crew sync across all devices.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }

            // Import plist
            Section {
                Button {
                    showPlistImporter = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "doc.badge.plus")
                            .foregroundStyle(Theme.orange)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Import GoogleService-Info.plist")
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .foregroundStyle(.primary)
                            Text("Upload the config file from your Firebase project")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(Theme.orange)
                    }
                }

                if FirebaseConfigStore.hasConfig {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Config Imported")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            if let project = FirebaseConfigStore.projectID {
                                Text("Project: \(project)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Connect") {
                            if FirebaseConfigStore.configureFirebase() {
                                sync.reconnect()
                            }
                        }
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.orange)
                    }
                }
            } header: {
                Label("Firebase Config", systemImage: "doc.fill")
            } footer: {
                Text("Import the GoogleService-Info.plist file downloaded from your Firebase Console. This replaces the need to add it in Xcode.")
            }

            // Setup instructions
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("How to set up Firebase:")
                        .font(.subheadline)
                        .fontWeight(.semibold)

                    stepRow(1, "Go to console.firebase.google.com")
                    stepRow(2, "Create a project")
                    stepRow(3, "Click Add App → iOS")
                    stepRow(4, "Enter Bundle ID: YourCompanyNameHere")
                    stepRow(5, "In Firebase Console, enable Authentication → Anonymous")
                    stepRow(6, "Enable Cloud Firestore (start in test mode)")
                    stepRow(7, "Download GoogleService-Info.plist")
                    stepRow(8, "Import the GoogleService-Info.plist file by clicking above on the import button")
                }
                .padding(.vertical, 4)
            } header: {
                Label("Setup Guide", systemImage: "questionmark.circle")
            }
        }
    }

    private func stepRow(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number).")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundStyle(Theme.orange)
                .frame(width: 16, alignment: .trailing)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

}

// MARK: - Crew Message Sheet

struct CrewMessageSheet: View {
    @State private var sync = CrewSyncManager.shared
    @State private var crewMessage = ""
    @State private var selectedCrewID: String?
    @Environment(\.dismiss) private var dismiss

    private var selectedCrew: JoinedCrew? {
        sync.joinedCrews.first { $0.id == selectedCrewID }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Crew selector along the top
            if sync.joinedCrews.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(sync.joinedCrews) { crew in
                            Button {
                                withAnimation {
                                    selectedCrewID = crew.id
                                    sync.startMessagesListener(forCrewID: crew.id)
                                }
                            } label: {
                                VStack(spacing: 4) {
                                    ZStack(alignment: .bottomTrailing) {
                                        Image(systemName: "person.3.fill")
                                            .font(.title2)
                                            .foregroundStyle(crew.id == selectedCrewID ? Theme.orange : .secondary)
                                            .frame(width: 44, height: 44)
                                            .background(crew.id == selectedCrewID ? Theme.orange.opacity(0.15) : Color.secondary.opacity(0.1))
                                            .clipShape(Circle())
                                        if crew.id == selectedCrewID {
                                            Circle()
                                                .fill(Theme.orange)
                                                .frame(width: 10, height: 10)
                                                .overlay(Circle().stroke(.white, lineWidth: 1.5))
                                        }
                                    }
                                    Text(crew.name)
                                        .font(.caption2)
                                        .fontWeight(crew.id == selectedCrewID ? .semibold : .regular)
                                        .foregroundStyle(crew.id == selectedCrewID ? Theme.orange : .secondary)
                                        .lineLimit(1)
                                        .frame(width: 70)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }
                .background(Color(.systemBackground))

                Divider()
            }

            // Chat messages
            ScrollViewReader { proxy in
                ScrollView {
                    if sync.chatMessages.isEmpty {
                        VStack(spacing: 12) {
                            Spacer().frame(height: 60)
                            Image(systemName: "bubble.left.and.bubble.right")
                                .font(.system(size: 40))
                                .foregroundStyle(.secondary.opacity(0.4))
                            Text("No messages yet")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if let crew = selectedCrew {
                                Text("Send the first message to \(crew.name)")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        LazyVStack(spacing: 4) {
                            ForEach(sync.chatMessages) { message in
                                ChatBubbleView(message: message)
                                    .id(message.id)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                    }
                }
                .onChange(of: sync.chatMessages.count) {
                    if let last = sync.chatMessages.last {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }

            Divider()

            // Compose bar
            HStack(spacing: 10) {
                TextField("Message...", text: $crewMessage, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...5)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                Button {
                    if let crewID = selectedCrewID {
                        sync.sendCrewMessage(crewMessage, from: sync.deviceName, toCrewID: crewID)
                    }
                    crewMessage = ""
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .foregroundStyle(crewMessage.isEmpty || selectedCrewID == nil ? .gray : Theme.orange)
                }
                .disabled(crewMessage.isEmpty || selectedCrewID == nil)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.systemBackground))
        }
        .navigationTitle(selectedCrew?.name ?? "Message Crew")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { dismiss() }
                    .fontWeight(.semibold)
            }
        }
        .onAppear {
            if selectedCrewID == nil {
                selectedCrewID = sync.activeCrew?.id ?? sync.joinedCrews.first?.id
            }
            if let id = selectedCrewID {
                sync.startMessagesListener(forCrewID: id)
            }
        }
        .onDisappear {
            sync.stopMessagesListener()
        }
    }
}

// MARK: - Chat Bubble View

struct ChatBubbleView: View {
    let message: CrewChatMessage

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.isFromMe { Spacer(minLength: 60) }

            VStack(alignment: message.isFromMe ? .trailing : .leading, spacing: 2) {
                if !message.isFromMe {
                    Text(message.senderName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.orange)
                        .padding(.leading, 4)
                }

                Text(message.text)
                    .font(.subheadline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(message.isFromMe ? Theme.orange : Color(.systemGray5))
                    .foregroundStyle(message.isFromMe ? .white : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                Text(message.sentAt.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 4)
            }

            if !message.isFromMe { Spacer(minLength: 60) }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Add Member From Other Crew Sheet

struct AddMemberFromOtherCrewSheet: View {
    let targetCrewID: String
    let otherCrewMembers: [String: [CrewMember]]
    @State private var sync = CrewSyncManager.shared
    @State private var isAdding: String?
    @State private var addedMembers: Set<String> = []
    @State private var errorMsg: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if otherCrewMembers.isEmpty {
                    Section {
                        VStack(spacing: 12) {
                            Image(systemName: "person.2.slash")
                                .font(.system(size: 36))
                                .foregroundStyle(.secondary.opacity(0.5))
                            Text("No members to add")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text("All members from your other crews are already in this crew.")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    }
                } else {
                    ForEach(Array(otherCrewMembers.keys.sorted()), id: \.self) { crewName in
                        Section {
                            ForEach(otherCrewMembers[crewName] ?? []) { member in
                                HStack(spacing: 12) {
                                    Image(systemName: "person.fill")
                                        .foregroundStyle(.blue)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(member.name)
                                            .font(.subheadline)
                                        Text(member.role == "lead" ? "Admin" : "Crew")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if addedMembers.contains(member.id) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.green)
                                    } else if isAdding == member.id {
                                        ProgressView()
                                    } else {
                                        Button {
                                            Task {
                                                isAdding = member.id
                                                errorMsg = nil
                                                do {
                                                    try await sync.addMember(member, toCrewID: targetCrewID)
                                                    addedMembers.insert(member.id)
                                                } catch {
                                                    errorMsg = error.localizedDescription
                                                }
                                                isAdding = nil
                                            }
                                        } label: {
                                            Text("Add")
                                                .font(.subheadline)
                                                .fontWeight(.semibold)
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 6)
                                                .background(Theme.orange)
                                                .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        } header: {
                            Text("From \(crewName)")
                        }
                    }
                }

                if let error = errorMsg {
                    Section {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }
            }
            .navigationTitle("Add Members")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        CrewSyncSettingsView()
    }
}
