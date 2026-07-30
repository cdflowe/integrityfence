import Foundation
import UIKit
import Network
@preconcurrency import FirebaseCore
@preconcurrency import FirebaseFirestore
@preconcurrency import FirebaseAuth
@preconcurrency import FirebaseMessaging

// MARK: - Crew Sync Error

enum CrewSyncError: LocalizedError {
    case notConfigured
    case invalidInviteCode
    case alreadyInCrew
    case notInCrew
    case firebaseError(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Firebase is not configured. Add GoogleService-Info.plist to the project."
        case .invalidInviteCode: return "Invalid invite code. Check the code and try again."
        case .alreadyInCrew: return "You are already in this crew."
        case .notInCrew: return "You are not in a crew."
        case .firebaseError(let msg): return msg
        }
    }
}

// MARK: - Crew Member Model

struct CrewMember: Identifiable, Codable {
    var id: String          // deviceID
    var name: String
    var role: String        // "lead" or "crew"
    var joinedAt: Date
    var isOnline: Bool = false
}

// MARK: - Crew Message Model

struct CrewChatMessage: Identifiable {
    var id: String              // Firestore document ID
    var text: String
    var senderID: String
    var senderName: String
    var sentAt: Date
    var isFromMe: Bool = false
}

// MARK: - Joined Crew Model

struct JoinedCrew: Codable, Identifiable {
    var id: String           // Firestore crew document ID
    var name: String
    var inviteCode: String
    var role: String         // "lead" or "crew"
    var joinedAt: Date
}

// MARK: - Crew Sync Manager

@Observable
class CrewSyncManager {
    static let shared = CrewSyncManager()

    // MARK: Device Identity

    var deviceID: String
    var deviceName: String {
        didSet { UserDefaults.standard.set(deviceName, forKey: "crew_deviceName") }
    }

    // MARK: Crew State

    /// All crews the user has joined
    private(set) var joinedCrews: [JoinedCrew] = [] {
        didSet { persistJoinedCrews() }
    }

    /// The currently active crew (for syncing leads, viewing members, sending messages)
    private(set) var activeCrewIndex: Int {
        didSet { UserDefaults.standard.set(activeCrewIndex, forKey: "crew_activeIndex") }
    }

    /// Convenience: the currently active crew, if any
    var activeCrew: JoinedCrew? {
        guard !joinedCrews.isEmpty, activeCrewIndex >= 0, activeCrewIndex < joinedCrews.count else { return nil }
        return joinedCrews[activeCrewIndex]
    }

    // Legacy computed properties for backward compatibility with UI
    var crewID: String? { activeCrew?.id }
    var crewName: String { activeCrew?.name ?? "" }
    var inviteCode: String { activeCrew?.inviteCode ?? "" }

    var members: [CrewMember] = []
    var isConnected: Bool { activeCrew != nil && isFirebaseReady }
    var isFirebaseReady: Bool = false
    var isOffline: Bool = false
    private var networkMonitor: NWPathMonitor?
    var isSyncing = false
    var lastSyncDate: Date?
    var errorMessage: String?
    var syncEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "crew_syncEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "crew_syncEnabled") }
    }

    // MARK: Messages

    var chatMessages: [CrewChatMessage] = []
    private var messagesListener: ListenerRegistration?

    // MARK: Private

    private var db: Firestore?
    private var pinListeners: [String: ListenerRegistration] = [:]
    /// Listeners keyed by crew ID
    private var leadsListeners: [String: ListenerRegistration] = [:]
    private var membersListeners: [String: ListenerRegistration] = [:]
    private var isProcessingRemoteChange = false

    // MARK: - Init

    init() {
        if let saved = UserDefaults.standard.string(forKey: "crew_deviceID") {
            deviceID = saved
        } else {
            let newID = UUID().uuidString
            UserDefaults.standard.set(newID, forKey: "crew_deviceID")
            deviceID = newID
        }
        deviceName = UserDefaults.standard.string(forKey: "crew_deviceName") ?? UIDevice.current.name
        activeCrewIndex = UserDefaults.standard.integer(forKey: "crew_activeIndex")
        syncEnabled = UserDefaults.standard.object(forKey: "crew_syncEnabled") == nil ? true : UserDefaults.standard.bool(forKey: "crew_syncEnabled")

        // Load joined crews
        loadJoinedCrews()

        // Migrate from single-crew format if needed
        migrateFromSingleCrew()
    }

    private func migrateFromSingleCrew() {
        if joinedCrews.isEmpty,
           let oldCrewID = UserDefaults.standard.string(forKey: "crew_crewID"),
           !oldCrewID.isEmpty {
            let legacy = JoinedCrew(
                id: oldCrewID,
                name: UserDefaults.standard.string(forKey: "crew_crewName") ?? "",
                inviteCode: UserDefaults.standard.string(forKey: "crew_inviteCode") ?? "",
                role: "crew",
                joinedAt: Date()
            )
            joinedCrews = [legacy]
            activeCrewIndex = 0
            // Clean up old keys
            UserDefaults.standard.removeObject(forKey: "crew_crewID")
            UserDefaults.standard.removeObject(forKey: "crew_crewName")
            UserDefaults.standard.removeObject(forKey: "crew_inviteCode")
        }
    }

    private func persistJoinedCrews() {
        if let data = try? JSONEncoder().encode(joinedCrews) {
            UserDefaults.standard.set(data, forKey: "crew_joinedCrews")
        }
    }

    private func loadJoinedCrews() {
        if let data = UserDefaults.standard.data(forKey: "crew_joinedCrews"),
           let crews = try? JSONDecoder().decode([JoinedCrew].self, from: data) {
            joinedCrews = crews
        }
        // Clamp active index
        if activeCrewIndex >= joinedCrews.count {
            activeCrewIndex = max(0, joinedCrews.count - 1)
        }
    }

    // MARK: - Firebase Configuration

    /// Call this from the app's init after FirebaseApp.configure()
    func configure() {
        // Don't auto-reconnect if user explicitly disconnected
        if UserDefaults.standard.bool(forKey: "crew_disconnected") { return }

        guard FirebaseApp.app() != nil else {
            isFirebaseReady = false
            return
        }
        db = Firestore.firestore()
        isFirebaseReady = true

        // Sign in anonymously for Firestore access
        if Auth.auth().currentUser == nil {
            Auth.auth().signInAnonymously { _, error in
                if let error {
                    self.errorMessage = "Auth error: \(error.localizedDescription)"
                }
            }
        }

        // Start listening for all joined crews
        for crew in joinedCrews {
            startListening(forCrewID: crew.id)
            updateOnlineStatus(online: true, forCrewID: crew.id)
        }

        // Monitor network connectivity
        startNetworkMonitor()
    }

    private func startNetworkMonitor() {
        networkMonitor?.cancel()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                self?.isOffline = (path.status != .satisfied)
            }
        }
        monitor.start(queue: DispatchQueue(label: "network.monitor"))
        networkMonitor = monitor
    }

    // MARK: - Create Crew

    func createCrew(name: String) async throws {
        guard let db else { throw CrewSyncError.notConfigured }

        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }

        let code = generateInviteCode()
        let crewRef = db.collection("crews").document()

        let crewData: [String: Any] = [
            "name": name,
            "inviteCode": code,
            "adminDeviceID": deviceID,
            "createdAt": FieldValue.serverTimestamp()
        ]
        try await crewRef.setData(crewData)

        // Add self as admin member
        let memberData: [String: Any] = [
            "name": deviceName,
            "role": "lead",
            "joinedAt": FieldValue.serverTimestamp(),
            "isOnline": true
        ]
        try await crewRef.collection("members").document(deviceID).setData(memberData)

        let newCrew = JoinedCrew(
            id: crewRef.documentID,
            name: name,
            inviteCode: code,
            role: "lead",
            joinedAt: Date()
        )
        joinedCrews.append(newCrew)
        activeCrewIndex = joinedCrews.count - 1

        startListening(forCrewID: newCrew.id)

        // Push current PINs to the new crew
        syncPINsToFirebase()

        // Push all existing leads to the crew
        await syncAllLeadsToCloud()
    }

    // MARK: - Join Crew

    func joinCrew(code: String) async throws {
        guard let db else { throw CrewSyncError.notConfigured }

        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }

        let cleanCode = code.uppercased().trimmingCharacters(in: .whitespaces)

        // Check if already in this crew
        if joinedCrews.contains(where: { $0.inviteCode == cleanCode }) {
            throw CrewSyncError.alreadyInCrew
        }

        let snapshot = try await db.collection("crews")
            .whereField("inviteCode", isEqualTo: cleanCode)
            .getDocuments()

        guard let doc = snapshot.documents.first else {
            throw CrewSyncError.invalidInviteCode
        }

        // Add self as crew member
        let memberData: [String: Any] = [
            "name": deviceName,
            "role": "crew",
            "joinedAt": FieldValue.serverTimestamp(),
            "isOnline": true
        ]
        try await doc.reference.collection("members").document(deviceID).setData(memberData)

        let newCrew = JoinedCrew(
            id: doc.documentID,
            name: doc.data()["name"] as? String ?? "",
            inviteCode: cleanCode,
            role: "crew",
            joinedAt: Date()
        )
        joinedCrews.append(newCrew)
        activeCrewIndex = joinedCrews.count - 1

        startListening(forCrewID: newCrew.id)

        // Pull existing crew leads
        await pullAllLeadsFromCloud()
    }

    // MARK: - Leave Crew

    func leaveCrew() async throws {
        guard let db, let crew = activeCrew else { throw CrewSyncError.notInCrew }

        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }

        stopListening(forCrewID: crew.id)

        // Remove self from members
        try await db.collection("crews").document(crew.id)
            .collection("members").document(deviceID).delete()

        joinedCrews.removeAll { $0.id == crew.id }
        members = []

        // Switch to another crew if available
        if !joinedCrews.isEmpty {
            activeCrewIndex = 0
            loadMembersForActiveCrew()
        } else {
            activeCrewIndex = 0
        }
    }

    /// Leave a specific crew by ID (used when managing multiple crews)
    func leaveCrew(id: String) async throws {
        guard let db else { throw CrewSyncError.notConfigured }
        guard joinedCrews.contains(where: { $0.id == id }) else { throw CrewSyncError.notInCrew }

        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }

        stopListening(forCrewID: id)

        try await db.collection("crews").document(id)
            .collection("members").document(deviceID).delete()

        let wasActive = activeCrew?.id == id
        joinedCrews.removeAll { $0.id == id }

        if wasActive {
            members = []
            activeCrewIndex = 0
            if activeCrew != nil {
                loadMembersForActiveCrew()
            }
        }
    }

    // MARK: - Manage Members (Admin)

    /// Remove a member from a specific crew (admin only)
    func removeMember(_ memberID: String, fromCrewID crewID: String) async throws {
        guard let db else { throw CrewSyncError.notConfigured }
        guard let crew = joinedCrews.first(where: { $0.id == crewID }),
              crew.role == "lead" else {
            throw CrewSyncError.firebaseError("Only admins can remove members.")
        }
        guard memberID != deviceID else {
            throw CrewSyncError.firebaseError("You cannot remove yourself. Use Leave Crew instead.")
        }

        try await db.collection("crews").document(crewID)
            .collection("members").document(memberID).delete()

        // If viewing this crew, update the local members list
        if activeCrew?.id == crewID {
            members.removeAll { $0.id == memberID }
        }
    }

    /// Add a member from another crew into a target crew (admin only)
    func addMember(_ member: CrewMember, toCrewID crewID: String) async throws {
        guard let db else { throw CrewSyncError.notConfigured }
        guard let crew = joinedCrews.first(where: { $0.id == crewID }),
              crew.role == "lead" else {
            throw CrewSyncError.firebaseError("Only admins can add members.")
        }

        // Check if member already exists in target crew
        let doc = try await db.collection("crews").document(crewID)
            .collection("members").document(member.id).getDocument()
        if doc.exists {
            throw CrewSyncError.firebaseError("\(member.name) is already in this crew.")
        }

        let memberData: [String: Any] = [
            "name": member.name,
            "role": "crew",
            "joinedAt": FieldValue.serverTimestamp(),
            "isOnline": false
        ]
        try await db.collection("crews").document(crewID)
            .collection("members").document(member.id).setData(memberData)

        // Refresh if viewing this crew
        if activeCrew?.id == crewID {
            loadMembersForActiveCrew()
        }
    }

    /// Fetch members for all other crews (for the "add from other crews" feature)
    func fetchMembersFromOtherCrews(excludingCrewID crewID: String) async -> [String: [CrewMember]] {
        var result: [String: [CrewMember]] = [:]
        for crew in joinedCrews where crew.id != crewID {
            let members = await fetchMembers(forCrewID: crew.id)
            // Exclude members already in the target crew
            let currentMemberIDs = Set(self.members.map(\.id))
            let filtered = members.filter { !currentMemberIDs.contains($0.id) }
            if !filtered.isEmpty {
                result[crew.name] = filtered
            }
        }
        return result
    }

    // MARK: - Disconnect from Firebase

    /// Fully disconnect from Firebase — stop all listeners, clear crew data, go offline
    func disconnect() {
        // Stop all listeners
        stopAllListeners()
        stopMessagesListener()

        // Set offline on all crews
        for crew in joinedCrews {
            updateOnlineStatus(online: false, forCrewID: crew.id)
        }

        // Clear all local crew state
        joinedCrews = []
        members = []
        activeCrewIndex = 0
        chatMessages = []
        lastSyncDate = nil
        errorMessage = nil
        isFirebaseReady = false

        // Clear persisted data
        UserDefaults.standard.removeObject(forKey: "crew_joinedCrews")
        UserDefaults.standard.removeObject(forKey: "crew_activeIndex")
        UserDefaults.standard.removeObject(forKey: "crew_syncEnabled")

        // Mark as explicitly disconnected so configure() won't auto-reconnect on next launch
        UserDefaults.standard.set(true, forKey: "crew_disconnected")

        // Disconnect Firestore
        db = nil
    }

    /// Reconnect to Firebase after a disconnect
    func reconnect() {
        UserDefaults.standard.removeObject(forKey: "crew_disconnected")
        configure()
    }

    /// Switch the active crew
    func setActiveCrew(index: Int) {
        guard index >= 0, index < joinedCrews.count else { return }
        activeCrewIndex = index
        members = []
        loadMembersForActiveCrew()
    }

    /// Switch active crew by ID
    func setActiveCrew(id: String) {
        if let index = joinedCrews.firstIndex(where: { $0.id == id }) {
            setActiveCrew(index: index)
        }
    }

    private func loadMembersForActiveCrew() {
        guard let db, let crew = activeCrew else { return }
        db.collection("crews").document(crew.id)
            .collection("members").getDocuments { snapshot, error in
                guard let snapshot else { return }
                self.members = snapshot.documents.compactMap { doc in
                    let data = doc.data()
                    return CrewMember(
                        id: doc.documentID,
                        name: data["name"] as? String ?? "Unknown",
                        role: data["role"] as? String ?? "crew",
                        joinedAt: (data["joinedAt"] as? Timestamp)?.dateValue() ?? Date(),
                        isOnline: data["isOnline"] as? Bool ?? false
                    )
                }
            }
    }

    // MARK: - Sync Leads

    /// Push a single lead to all joined crews
    func syncLead(_ lead: Lead) {
        guard let db, syncEnabled, !isProcessingRemoteChange else { return }

        let data = encodeLead(lead)
        for crew in joinedCrews {
            db.collection("crews").document(crew.id)
                .collection("leads").document(lead.id.uuidString)
                .setData(data, merge: true) { error in
                    if let error {
                        self.errorMessage = "Sync error: \(error.localizedDescription)"
                    }
                }
        }
    }

    /// Remove a lead from all joined crews
    func deleteSyncedLead(_ leadID: UUID) {
        guard let db, syncEnabled else { return }

        for crew in joinedCrews {
            db.collection("crews").document(crew.id)
                .collection("leads").document(leadID.uuidString)
                .delete()
        }
    }

    /// Push all local leads to the active crew
    func syncAllLeadsToCloud() async {
        guard let db, let crew = activeCrew, syncEnabled else { return }
        isSyncing = true
        defer { isSyncing = false }

        let batch = db.batch()
        for lead in LeadStore.shared.leads {
            let ref = db.collection("crews").document(crew.id)
                .collection("leads").document(lead.id.uuidString)
            batch.setData(encodeLead(lead), forDocument: ref, merge: true)
        }
        do {
            try await batch.commit()
            lastSyncDate = Date()
        } catch {
            errorMessage = "Sync error: \(error.localizedDescription)"
        }
    }

    /// Pull all leads from the active crew to local
    func pullAllLeadsFromCloud() async {
        guard let db, let crew = activeCrew else { return }
        isSyncing = true
        defer { isSyncing = false }

        do {
            let snapshot = try await db.collection("crews").document(crew.id)
                .collection("leads").getDocuments()

            isProcessingRemoteChange = true
            defer { isProcessingRemoteChange = false }

            for doc in snapshot.documents {
                if let lead = decodeLead(from: doc.data(), documentID: doc.documentID) {
                    mergeLeadLocally(lead)
                }
            }
            lastSyncDate = Date()
        } catch {
            errorMessage = "Pull error: \(error.localizedDescription)"
        }
    }

    // MARK: - Send Crew Message

    /// Send a text message to the active crew
    func sendCrewMessage(_ message: String, from senderName: String) {
        guard let crew = activeCrew else { return }
        sendCrewMessage(message, from: senderName, toCrewID: crew.id)
    }

    /// Send a text message to a specific crew by ID
    func sendCrewMessage(_ message: String, from senderName: String, toCrewID crewID: String) {
        guard let db else { return }

        let messageData: [String: Any] = [
            "text": message,
            "senderID": deviceID,
            "senderName": senderName,
            "sentAt": FieldValue.serverTimestamp(),
            "read": false
        ]
        db.collection("crews").document(crewID)
            .collection("messages").addDocument(data: messageData)
    }

    /// Fetch members for a specific crew (async, returns array)
    func fetchMembers(forCrewID crewID: String) async -> [CrewMember] {
        guard let db else { return [] }
        do {
            let snapshot = try await db.collection("crews").document(crewID)
                .collection("members").getDocuments()
            return snapshot.documents.compactMap { doc in
                let data = doc.data()
                return CrewMember(
                    id: doc.documentID,
                    name: data["name"] as? String ?? "Unknown",
                    role: data["role"] as? String ?? "crew",
                    joinedAt: (data["joinedAt"] as? Timestamp)?.dateValue() ?? Date(),
                    isOnline: data["isOnline"] as? Bool ?? false
                )
            }
        } catch {
            return []
        }
    }

    // MARK: - Message Listening

    /// Start listening for messages on a specific crew (used by the chat UI)
    func startMessagesListener(forCrewID crewID: String) {
        stopMessagesListener()
        guard let db else { return }

        chatMessages = []
        messagesListener = db.collection("crews").document(crewID)
            .collection("messages")
            .order(by: "sentAt", descending: false)
            .limit(toLast: 100)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, let snapshot else { return }
                self.chatMessages = snapshot.documents.compactMap { doc in
                    let data = doc.data()
                    guard let text = data["text"] as? String,
                          let senderID = data["senderID"] as? String,
                          let senderName = data["senderName"] as? String
                    else { return nil }
                    let sentAt = (data["sentAt"] as? Timestamp)?.dateValue() ?? Date()
                    return CrewChatMessage(
                        id: doc.documentID,
                        text: text,
                        senderID: senderID,
                        senderName: senderName,
                        sentAt: sentAt,
                        isFromMe: senderID == self.deviceID
                    )
                }
            }
    }

    /// Stop the messages listener
    func stopMessagesListener() {
        messagesListener?.remove()
        messagesListener = nil
        chatMessages = []
    }

    // MARK: - Listeners

    private func startListening(forCrewID crewID: String) {
        guard let db else { return }

        // Listen for lead changes
        leadsListeners[crewID] = db.collection("crews").document(crewID)
            .collection("leads")
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, let snapshot else { return }
                guard !snapshot.metadata.hasPendingWrites else { return }

                self.isProcessingRemoteChange = true
                defer { self.isProcessingRemoteChange = false }

                for change in snapshot.documentChanges {
                    let data = change.document.data()
                    if let updatedBy = data["updatedBy"] as? String, updatedBy == self.deviceID {
                        continue
                    }

                    switch change.type {
                    case .added, .modified:
                        if let lead = self.decodeLead(from: data, documentID: change.document.documentID) {
                            self.mergeLeadLocally(lead)
                        }
                    case .removed:
                        if let id = UUID(uuidString: change.document.documentID) {
                            LeadStore.shared.leads.removeAll { $0.id == id }
                        }
                    }
                }
                self.lastSyncDate = Date()
            }

        // Listen for member changes (only update members array for active crew)
        membersListeners[crewID] = db.collection("crews").document(crewID)
            .collection("members")
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, let snapshot else { return }
                // Only update the displayed members if this is the active crew
                guard self.activeCrew?.id == crewID else { return }
                self.members = snapshot.documents.compactMap { doc in
                    let data = doc.data()
                    return CrewMember(
                        id: doc.documentID,
                        name: data["name"] as? String ?? "Unknown",
                        role: data["role"] as? String ?? "crew",
                        joinedAt: (data["joinedAt"] as? Timestamp)?.dateValue() ?? Date(),
                        isOnline: data["isOnline"] as? Bool ?? false
                    )
                }
            }

        // Listen for PIN changes on the crew document
        pinListeners[crewID] = db.collection("crews").document(crewID)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, let snapshot, snapshot.exists else { return }
                guard !snapshot.metadata.hasPendingWrites else { return }
                let data = snapshot.data() ?? [:]
                guard let updatedBy = data["pinUpdatedBy"] as? String, updatedBy != self.deviceID else { return }
                self.applyRemotePINs(from: data)
            }
    }

    private func stopListening(forCrewID crewID: String) {
        leadsListeners[crewID]?.remove()
        leadsListeners.removeValue(forKey: crewID)
        membersListeners[crewID]?.remove()
        membersListeners.removeValue(forKey: crewID)
        pinListeners[crewID]?.remove()
        pinListeners.removeValue(forKey: crewID)
    }

    private func stopAllListeners() {
        for (_, listener) in leadsListeners { listener.remove() }
        leadsListeners.removeAll()
        for (_, listener) in membersListeners { listener.remove() }
        membersListeners.removeAll()
        for (_, listener) in pinListeners { listener.remove() }
        pinListeners.removeAll()
    }

    private func updateOnlineStatus(online: Bool, forCrewID specificCrewID: String? = nil) {
        guard let db else { return }
        let crewIDs: [String]
        if let specificCrewID {
            crewIDs = [specificCrewID]
        } else {
            crewIDs = joinedCrews.map(\.id)
        }
        for id in crewIDs {
            db.collection("crews").document(id)
                .collection("members").document(deviceID)
                .updateData(["isOnline": online, "name": deviceName])
        }
    }

    // MARK: - PIN Sync

    func syncPINsToFirebase() {
        guard let db, isFirebaseReady else { return }
        let auth = AuthManager.shared
        let pinData: [String: Any] = [
            "adminPIN": auth.leadPIN,
            "crewPIN": auth.crewPIN,
            "crewPINEnabled": auth.crewPINEnabled,
            "pinUpdatedBy": deviceID,
            "pinUpdatedAt": FieldValue.serverTimestamp()
        ]
        for crew in joinedCrews {
            db.collection("crews").document(crew.id).updateData(pinData)
        }
    }

    private func applyRemotePINs(from data: [String: Any]) {
        let auth = AuthManager.shared
        if let adminPIN = data["adminPIN"] as? String {
            auth.leadPIN = adminPIN
            if adminPIN != "0000" {
                auth.markAdminPINSet()
            }
        }
        if let crewPIN = data["crewPIN"] as? String {
            auth.crewPIN = crewPIN
        }
        if let enabled = data["crewPINEnabled"] as? Bool {
            auth.crewPINEnabled = enabled
        }
    }

    /// Call when app enters background
    func appDidEnterBackground() {
        updateOnlineStatus(online: false)
    }

    /// Call when app enters foreground
    func appWillEnterForeground() {
        updateOnlineStatus(online: true)
    }

    // MARK: - Encode / Decode Lead

    private func encodeLead(_ lead: Lead) -> [String: Any] {
        var data: [String: Any] = [
            "name": lead.name,
            "phone": lead.phone,
            "address": lead.address,
            "notes": lead.notes,
            "status": lead.status.rawValue,
            "source": lead.source.rawValue,
            "fenceType": lead.fenceType,
            "createdDate": Timestamp(date: lead.createdDate),
            "entryType": lead.entryType.rawValue,
            "crewName": lead.crewName,
            "engagementDuration": lead.engagementDuration,
            "updatedBy": deviceID,
            "updatedAt": FieldValue.serverTimestamp()
        ]
        if let date = lead.scheduledDate {
            data["scheduledDate"] = Timestamp(date: date)
        }
        if let total = lead.estimateTotal {
            data["estimateTotal"] = total
        }
        if let bidID = lead.linkedBidID {
            data["linkedBidID"] = bidID.uuidString
        }
        return data
    }

    private func decodeLead(from data: [String: Any], documentID: String) -> Lead? {
        guard let id = UUID(uuidString: documentID),
              let name = data["name"] as? String,
              let statusRaw = data["status"] as? String,
              let status = LeadStatus(rawValue: statusRaw),
              let sourceRaw = data["source"] as? String,
              let source = LeadSource(rawValue: sourceRaw),
              let createdTimestamp = data["createdDate"] as? Timestamp
        else { return nil }

        var lead = Lead(
            name: name,
            phone: data["phone"] as? String ?? "",
            address: data["address"] as? String ?? "",
            notes: data["notes"] as? String ?? "",
            status: status,
            source: source,
            fenceType: data["fenceType"] as? String ?? "",
            scheduledDate: (data["scheduledDate"] as? Timestamp)?.dateValue(),
            estimateTotal: data["estimateTotal"] as? Double,
            entryType: EntryType(rawValue: data["entryType"] as? String ?? "Lead") ?? .lead,
            crewName: data["crewName"] as? String ?? "",
            engagementDuration: data["engagementDuration"] as? String ?? "",
            linkedBidID: (data["linkedBidID"] as? String).flatMap { UUID(uuidString: $0) }
        )
        // Preserve the Firestore document ID as the lead ID
        lead = Lead(existingID: id, from: lead, createdDate: createdTimestamp.dateValue())
        return lead
    }

    private func mergeLeadLocally(_ remoteLead: Lead) {
        let store = LeadStore.shared
        if let idx = store.leads.firstIndex(where: { $0.id == remoteLead.id }) {
            store.leads[idx] = remoteLead
        } else {
            store.leads.insert(remoteLead, at: 0)
        }
        // Save locally without triggering another sync
        store.saveWithoutSync()
    }

    // MARK: - Invite Code Generator

    private func generateInviteCode() -> String {
        let chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        let code = String((0..<6).map { _ in chars.randomElement()! })
        return "IF-\(code)"
    }
}

// MARK: - Lead Extension for Firestore Reconstruction

extension Lead {
    /// Create a Lead preserving an existing ID (for Firestore sync)
    init(existingID: UUID, from source: Lead, createdDate: Date) {
        self.id = existingID
        self.name = source.name
        self.phone = source.phone
        self.address = source.address
        self.notes = source.notes
        self.status = source.status
        self.source = source.source
        self.fenceType = source.fenceType
        self.scheduledDate = source.scheduledDate
        self.createdDate = createdDate
        self.estimateTotal = source.estimateTotal
        self.entryType = source.entryType
        self.crewName = source.crewName
        self.engagementDuration = source.engagementDuration
        self.linkedBidID = source.linkedBidID
    }
}
