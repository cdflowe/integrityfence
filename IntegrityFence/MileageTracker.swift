import Foundation
import CoreLocation
import Combine
import SwiftUI
import MapKit

// MARK: - Mileage Trip Model

struct MileageTrip: Codable, Identifiable {
    let id: UUID
    let startDate: Date
    var endDate: Date?
    var distanceMiles: Double
    var startAddress: String
    var endAddress: String
    var isActive: Bool
    var bidID: UUID?          // Assigned saved bid (nil = unassigned)
    var category: String?     // "Lead" for generic category, nil = unassigned

    init() {
        self.id = UUID()
        self.startDate = Date()
        self.endDate = nil
        self.distanceMiles = 0
        self.startAddress = ""
        self.endAddress = ""
        self.isActive = true
        self.bidID = nil
        self.category = nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        startDate = try c.decode(Date.self, forKey: .startDate)
        endDate = try c.decodeIfPresent(Date.self, forKey: .endDate)
        distanceMiles = try c.decode(Double.self, forKey: .distanceMiles)
        startAddress = try c.decodeIfPresent(String.self, forKey: .startAddress) ?? ""
        endAddress = try c.decodeIfPresent(String.self, forKey: .endAddress) ?? ""
        isActive = try c.decode(Bool.self, forKey: .isActive)
        bidID = try c.decodeIfPresent(UUID.self, forKey: .bidID)
        category = try c.decodeIfPresent(String.self, forKey: .category)
    }

    /// Display label for the assignment
    var assignmentLabel: String {
        if let bidID = bidID {
            let bids = BidsStore.shared
            if let bid = bids.bids.first(where: { $0.id == bidID }) {
                return bid.customerName.isEmpty ? "Bid" : bid.customerName
            }
            return "Bid"
        }
        if let cat = category { return cat }
        return "Unassigned"
    }

    var isAssigned: Bool {
        bidID != nil || category != nil
    }
}

// MARK: - Mileage Settings

@Observable
class MileageSettings {
    static let shared = MileageSettings()
    private let prefix = "mileage_"

    var irsRate: Double {
        didSet { UserDefaults.standard.set(irsRate, forKey: prefix + "irsRate") }
    }

    init() {
        // 2024 IRS standard mileage rate
        let saved = UserDefaults.standard.double(forKey: prefix + "irsRate")
        irsRate = saved > 0 ? saved : 0.67
    }
}

// MARK: - Mileage Store

@Observable
class MileageStore {
    static let shared = MileageStore()
    var trips: [MileageTrip] = []
    private let key = "mileageTrips"

    init() { load() }

    var activeTrip: MileageTrip? {
        trips.first(where: { $0.isActive })
    }

    var totalMiles: Double {
        trips.filter { !$0.isActive }.reduce(0) { $0 + $1.distanceMiles }
    }

    var totalDeduction: Double {
        totalMiles * MileageSettings.shared.irsRate
    }

    var currentYearTrips: [MileageTrip] {
        let cal = Calendar.current
        let year = cal.component(.year, from: Date())
        return trips.filter {
            !$0.isActive && cal.component(.year, from: $0.startDate) == year
        }
    }

    var currentYearMiles: Double {
        currentYearTrips.reduce(0) { $0 + $1.distanceMiles }
    }

    var currentYearDeduction: Double {
        currentYearMiles * MileageSettings.shared.irsRate
    }

    func startTrip() -> MileageTrip {
        let trip = MileageTrip()
        trips.insert(trip, at: 0)
        persist()
        return trip
    }

    func updateActiveTrip(distance: Double) {
        guard let idx = trips.firstIndex(where: { $0.isActive }) else { return }
        trips[idx].distanceMiles = distance
        persist()
    }

    func endTrip(endAddress: String = "") {
        guard let idx = trips.firstIndex(where: { $0.isActive }) else { return }
        trips[idx].isActive = false
        trips[idx].endDate = Date()
        trips[idx].endAddress = endAddress
        persist()
    }

    func setStartAddress(_ address: String) {
        guard let idx = trips.firstIndex(where: { $0.isActive }) else { return }
        trips[idx].startAddress = address
        persist()
    }

    func deleteTrip(_ trip: MileageTrip) {
        trips.removeAll { $0.id == trip.id }
        persist()
    }

    // MARK: - Bid Assignment

    func assignTrip(_ tripID: UUID, toBidID bidID: UUID) {
        guard let idx = trips.firstIndex(where: { $0.id == tripID }) else { return }
        trips[idx].bidID = bidID
        trips[idx].category = nil
        persist()
    }

    func assignTrip(_ tripID: UUID, toCategory category: String) {
        guard let idx = trips.firstIndex(where: { $0.id == tripID }) else { return }
        trips[idx].category = category
        trips[idx].bidID = nil
        persist()
    }

    func unassignTrip(_ tripID: UUID) {
        guard let idx = trips.firstIndex(where: { $0.id == tripID }) else { return }
        trips[idx].bidID = nil
        trips[idx].category = nil
        persist()
    }

    /// All completed trips assigned to a specific bid
    func trips(for bidID: UUID) -> [MileageTrip] {
        trips.filter { !$0.isActive && $0.bidID == bidID }
    }

    /// Total miles driven for a specific bid
    func totalMiles(for bidID: UUID) -> Double {
        trips(for: bidID).reduce(0) { $0 + $1.distanceMiles }
    }

    /// Total mileage deduction for a specific bid
    func totalDeduction(for bidID: UUID) -> Double {
        totalMiles(for: bidID) * MileageSettings.shared.irsRate
    }

    /// The most recently ended trip (for showing assignment sheet)
    var lastCompletedTrip: MileageTrip? {
        trips.first(where: { !$0.isActive })
    }

    /// Public persist for data import
    func forcePersist() { persist() }

    private func persist() {
        if let data = try? JSONEncoder().encode(trips) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([MileageTrip].self, from: data) {
            trips = decoded
        }
    }
}

// MARK: - Location Tracker

class MileageLocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = MileageLocationManager()

    private let manager = CLLocationManager()
    // Reverse geocoding handled via MapKit APIs

    @Published var isTracking = false
    @Published var currentDistance: Double = 0 // in miles
    @Published var lastLocation: CLLocation?
    @Published var authStatus: CLAuthorizationStatus = .notDetermined

    private var startLocation: CLLocation?
    private var totalDistance: CLLocationDistance = 0 // in meters

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 10 // update every 10 meters
        manager.allowsBackgroundLocationUpdates = false
        manager.activityType = .automotiveNavigation
        authStatus = manager.authorizationStatus

        // Resume active trip if app was killed
        if MileageStore.shared.activeTrip != nil {
            startTracking()
        }
    }

    func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }

    func startTracking() {
        requestPermission()
        totalDistance = 0
        currentDistance = 0
        lastLocation = nil
        startLocation = nil
        isTracking = true
        manager.startUpdatingLocation()
    }

    func stopTracking() {
        isTracking = false
        manager.stopUpdatingLocation()

        // Reverse geocode end location
        if let loc = lastLocation {
            Task {
                let addr = await Self.reverseGeocode(loc)
                await MainActor.run {
                    if let addr {
                        MileageStore.shared.endTrip(endAddress: addr)
                    } else {
                        MileageStore.shared.endTrip()
                    }
                }
            }
        } else {
            MileageStore.shared.endTrip()
        }

        startLocation = nil
        lastLocation = nil
        totalDistance = 0
        currentDistance = 0
    }

    // MARK: - CLLocationManagerDelegate

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard isTracking else { return }

        for location in locations {
            // Filter out inaccurate readings
            guard location.horizontalAccuracy >= 0, location.horizontalAccuracy < 50 else { continue }

            if startLocation == nil {
                startLocation = location
                // Reverse geocode start
                Task {
                    if let addr = await Self.reverseGeocode(location) {
                        await MainActor.run {
                            MileageStore.shared.setStartAddress(addr)
                        }
                    }
                }
            }

            if let last = lastLocation {
                let delta = location.distance(from: last)
                // Only count if moving reasonably (filter GPS drift when stationary)
                if delta > 5 && location.speed >= 0 {
                    totalDistance += delta
                    currentDistance = totalDistance / 1609.344 // meters to miles
                    MileageStore.shared.updateActiveTrip(distance: currentDistance)
                }
            }

            lastLocation = location
        }
    }

    func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus) {
        DispatchQueue.main.async {
            self.authStatus = status
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Silently handle
    }

    /// Reverse geocode a location into a human-readable address string using MapKit
    private static func reverseGeocode(_ location: CLLocation) async -> String? {
        do {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = "\(location.coordinate.latitude),\(location.coordinate.longitude)"
            request.region = MKCoordinateRegion(center: location.coordinate, latitudinalMeters: 100, longitudinalMeters: 100)
            let search = MKLocalSearch(request: request)
            let response = try await search.start()
            if let item = response.mapItems.first {
                if let addr = item.address {
                    return addr.shortAddress ?? addr.fullAddress
                }
                return item.name
            }
        } catch {}
        return nil
    }
}

// MARK: - Mileage Card View (for Home screen)

struct MileageCardView: View {
    @ObservedObject private var tracker = MileageLocationManager.shared
    @State private var store = MileageStore.shared
    @State private var bidsStore = BidsStore.shared
    @State private var showAssignSheet = false
    @State private var tripToAssign: MileageTrip?
    @State private var showBidPicker = false
    @State private var selectedBidID: UUID?

    /// The selected bid for pre-assignment
    private var selectedBidName: String? {
        guard let id = selectedBidID,
              let bid = bidsStore.bids.first(where: { $0.id == id }) else { return nil }
        return bid.customerName.isEmpty ? bid.category : bid.customerName
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "car.fill")
                    .foregroundStyle(Theme.orange)
                Text("Mileage Tracker")
                    .font(.headline)
                    .fontWeight(.bold)
                Spacer()
                if store.activeTrip != nil {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(.green)
                            .frame(width: 8, height: 8)
                        Text("Tracking")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
            }

            if tracker.isTracking {
                // Active tracking display
                VStack(spacing: 8) {
                    Text(String(format: "%.1f", tracker.currentDistance))
                        .font(.system(size: 48, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.orange)
                    Text("miles driven")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if let trip = store.activeTrip, !trip.startAddress.isEmpty {
                        Text("From: \(trip.startAddress)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    // Show which bid this trip is attached to
                    if let trip = store.activeTrip, let bidID = trip.bidID,
                       let bid = bidsStore.bids.first(where: { $0.id == bidID }) {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.text.fill")
                                .font(.caption)
                            Text(bid.customerName.isEmpty ? bid.category : bid.customerName)
                                .font(.caption)
                                .fontWeight(.medium)
                        }
                        .foregroundStyle(Theme.orange)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Theme.orange.opacity(0.12))
                        .clipShape(Capsule())
                    } else if let trip = store.activeTrip, let cat = trip.category {
                        HStack(spacing: 4) {
                            Image(systemName: "person.badge.plus")
                                .font(.caption)
                            Text(cat)
                                .font(.caption)
                                .fontWeight(.medium)
                        }
                        .foregroundStyle(.blue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.blue.opacity(0.12))
                        .clipShape(Capsule())
                    }
                }
                .padding(.vertical, 8)

                Button {
                    tracker.stopTracking()
                    // Show assignment sheet if no bid was pre-selected
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        if let lastTrip = store.lastCompletedTrip, !lastTrip.isAssigned {
                            tripToAssign = lastTrip
                            showAssignSheet = true
                        }
                    }
                    selectedBidID = nil
                } label: {
                    HStack {
                        Image(systemName: "stop.circle.fill")
                        Text("Check Out")
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(.red)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            } else {
                // Bid selector before check-in
                if !bidsStore.bids.isEmpty {
                    Button {
                        showBidPicker = true
                    } label: {
                        HStack {
                            Image(systemName: "doc.text.fill")
                                .foregroundStyle(Theme.orange)
                                .frame(width: 24)
                            if let name = selectedBidName {
                                Text(name)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            } else {
                                Text("Select Bid (optional)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    if tracker.authStatus == .notDetermined {
                        tracker.requestPermission()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                            startTripWithAssignment()
                        }
                    } else {
                        startTripWithAssignment()
                    }
                } label: {
                    HStack {
                        Image(systemName: "play.circle.fill")
                        Text("Check In")
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.orange)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding()
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .sheet(isPresented: $showAssignSheet) {
            if let trip = tripToAssign {
                MileageTripAssignmentSheet(trip: trip)
            }
        }
        .sheet(isPresented: $showBidPicker) {
            MileageBidPickerSheet(selectedBidID: $selectedBidID)
        }
    }

    private func startTripWithAssignment() {
        let trip = store.startTrip()
        // Pre-assign bid if one was selected
        if let bidID = selectedBidID {
            store.assignTrip(trip.id, toBidID: bidID)
        }
        tracker.startTracking()
    }
}

// MARK: - Mileage Bid Picker Sheet (pre-Check In)

struct MileageBidPickerSheet: View {
    @Binding var selectedBidID: UUID?
    @Environment(\.dismiss) private var dismiss
    @State private var bidsStore = BidsStore.shared
    @State private var searchText = ""

    private var filteredBids: [SavedBid] {
        let sorted = bidsStore.bids.sorted { $0.date > $1.date }
        if searchText.isEmpty { return sorted }
        return sorted.filter {
            $0.customerName.localizedCaseInsensitiveContains(searchText) ||
            $0.customerAddress.localizedCaseInsensitiveContains(searchText) ||
            $0.category.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                // No bid option
                Button {
                    selectedBidID = nil
                    dismiss()
                } label: {
                    HStack {
                        Image(systemName: "minus.circle")
                            .foregroundStyle(.secondary)
                            .frame(width: 28)
                        Text("No Bid (General)")
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Spacer()
                        if selectedBidID == nil {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Theme.orange)
                        }
                    }
                }
                .tint(.primary)

                Section("Saved Bids") {
                    ForEach(filteredBids) { bid in
                        Button {
                            selectedBidID = bid.id
                            dismiss()
                        } label: {
                            HStack {
                                Image(systemName: "doc.text.fill")
                                    .foregroundStyle(Theme.orange)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(bid.customerName.isEmpty ? "Unnamed Bid" : bid.customerName)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                    HStack(spacing: 6) {
                                        Text(bid.category)
                                        if !bid.customerAddress.isEmpty {
                                            Text("•")
                                            Text(bid.customerAddress)
                                                .lineLimit(1)
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selectedBidID == bid.id {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Theme.orange)
                                }
                            }
                        }
                        .tint(.primary)
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search bids...")
            .navigationTitle("Select Bid")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Mileage Trip Assignment Sheet

struct MileageTripAssignmentSheet: View {
    let trip: MileageTrip
    @Environment(\.dismiss) private var dismiss
    @State private var store = MileageStore.shared
    @State private var bidsStore = BidsStore.shared
    @State private var searchText = ""

    private var recentBids: [SavedBid] {
        let sorted = bidsStore.bids.sorted { $0.date > $1.date }
        if searchText.isEmpty { return Array(sorted.prefix(20)) }
        return sorted.filter {
            $0.customerName.localizedCaseInsensitiveContains(searchText) ||
            $0.customerAddress.localizedCaseInsensitiveContains(searchText) ||
            $0.category.localizedCaseInsensitiveContains(searchText)
        }
    }

    private let mileageSettings = MileageSettings.shared

    var body: some View {
        NavigationStack {
            List {
                // Trip summary
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(format: "%.1f miles", trip.distanceMiles))
                                .font(.title2)
                                .fontWeight(.bold)
                            if !trip.startAddress.isEmpty {
                                Text(trip.startAddress)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if !trip.endAddress.isEmpty {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.right")
                                        .font(.caption2)
                                    Text(trip.endAddress)
                                        .lineLimit(1)
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text(String(format: "$%.2f", trip.distanceMiles * mileageSettings.irsRate))
                            .font(.headline)
                            .foregroundStyle(.green)
                    }
                } header: {
                    Text("Trip Completed")
                }

                // Generic category
                Section {
                    Button {
                        store.assignTrip(trip.id, toCategory: "Lead")
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: "person.badge.plus")
                                .foregroundStyle(.blue)
                                .frame(width: 28)
                            VStack(alignment: .leading) {
                                Text("Lead / General")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                Text("Assign to general lead activity")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .tint(.primary)
                } header: {
                    Text("Category")
                }

                // Saved bids
                Section {
                    if recentBids.isEmpty {
                        Text("No saved bids")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(recentBids) { bid in
                            Button {
                                store.assignTrip(trip.id, toBidID: bid.id)
                                dismiss()
                            } label: {
                                HStack {
                                    Image(systemName: "doc.text.fill")
                                        .foregroundStyle(Theme.orange)
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(bid.customerName.isEmpty ? "Unnamed Bid" : bid.customerName)
                                            .font(.subheadline)
                                            .fontWeight(.medium)
                                        HStack(spacing: 6) {
                                            Text(bid.category)
                                            if !bid.customerAddress.isEmpty {
                                                Text("•")
                                                Text(bid.customerAddress)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(String(format: "$%.0f", bid.grandTotal))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(.primary)
                        }
                    }
                } header: {
                    Text("Assign to Bid")
                }
            }
            .searchable(text: $searchText, prompt: "Search bids...")
            .navigationTitle("Assign Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Skip") {
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - Mileage History View

struct MileageHistoryView: View {
    @State private var store = MileageStore.shared
    @State private var mileageSettings = MileageSettings.shared
    @State private var tripToReassign: MileageTrip?
    @State private var showReassignSheet = false

    private let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        List {
            Section {
                HStack {
                    StatBox(title: "Total Miles", value: String(format: "%.1f", store.currentYearMiles))
                    StatBox(title: "Trips", value: "\(store.currentYearTrips.count)")
                    StatBox(title: "Deduction", value: "$\(String(format: "%.2f", store.currentYearDeduction))")
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            Section("Trip History") {
                if store.trips.filter({ !$0.isActive }).isEmpty {
                    Text("No completed trips yet")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.trips.filter({ !$0.isActive })) { trip in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(String(format: "%.1f mi", trip.distanceMiles))
                                    .font(.headline)
                                Spacer()
                                Text("$\(String(format: "%.2f", trip.distanceMiles * mileageSettings.irsRate))")
                                    .font(.subheadline)
                                    .foregroundStyle(.green)
                            }

                            // Assignment badge
                            HStack(spacing: 4) {
                                if trip.bidID != nil {
                                    Image(systemName: "doc.text.fill")
                                        .font(.caption2)
                                        .foregroundStyle(Theme.orange)
                                    Text(trip.assignmentLabel)
                                        .font(.caption)
                                        .foregroundStyle(Theme.orange)
                                } else if trip.category != nil {
                                    Image(systemName: "person.badge.plus")
                                        .font(.caption2)
                                        .foregroundStyle(.blue)
                                    Text(trip.assignmentLabel)
                                        .font(.caption)
                                        .foregroundStyle(.blue)
                                } else {
                                    Image(systemName: "tag")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                    Text("Unassigned")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }

                            if !trip.startAddress.isEmpty {
                                Text(trip.startAddress)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if !trip.endAddress.isEmpty {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.right")
                                        .font(.caption2)
                                    Text(trip.endAddress)
                                        .lineLimit(1)
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Text(dateFormatter.string(from: trip.startDate))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            tripToReassign = trip
                            showReassignSheet = true
                        }
                    }
                    .onDelete { indexSet in
                        let completed = store.trips.filter { !$0.isActive }
                        for idx in indexSet {
                            store.deleteTrip(completed[idx])
                        }
                    }
                }
            }
        }
        .navigationTitle("Mileage History")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showReassignSheet) {
            if let trip = tripToReassign {
                MileageTripAssignmentSheet(trip: trip)
            }
        }
    }
}

private struct StatBox: View {
    let title: String
    let value: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title2)
                .fontWeight(.bold)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - IRS Mileage Log PDF

enum MileageLogPDFRenderer {

    static func renderToFile(year: Int? = nil) -> URL? {
        let data = render(year: year)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("IRS_Mileage_Log_\(year ?? Calendar.current.component(.year, from: Date())).pdf")
        do {
            try data.write(to: url)
            return url
        } catch { return nil }
    }

    static func render(year: Int? = nil) -> Data {
        let store = MileageStore.shared
        let settings = MileageSettings.shared
        let cal = Calendar.current
        let targetYear = year ?? cal.component(.year, from: Date())

        let trips = store.trips.filter {
            !$0.isActive && cal.component(.year, from: $0.startDate) == targetYear
        }.sorted { $0.startDate < $1.startDate }

        let totalMiles = trips.reduce(0) { $0 + $1.distanceMiles }
        let totalDeduction = totalMiles * settings.irsRate

        let pageW: CGFloat = 612
        let pageH: CGFloat = 792
        let margin: CGFloat = 36
        let contentW = pageW - margin * 2
        let orange = UIColor(red: 0.93, green: 0.55, blue: 0.14, alpha: 1.0)

        let dateFmt = DateFormatter()
        dateFmt.dateFormat = "MM/dd/yyyy"

        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "h:mm a"

        let format = UIGraphicsPDFRendererFormat()
        let renderer = UIGraphicsPDFRenderer(
            bounds: CGRect(x: 0, y: 0, width: pageW, height: pageH),
            format: format
        )

        return renderer.pdfData { ctx in
            var y: CGFloat = 0

            func newPage() {
                ctx.beginPage()
                y = margin
            }

            func checkPage(_ needed: CGFloat) {
                if y + needed > pageH - 50 {
                    drawFooter(ctx: ctx, pageW: pageW, pageH: pageH, margin: margin, contentW: contentW)
                    newPage()
                    drawTableHeader(at: &y, margin: margin, contentW: contentW, orange: orange)
                }
            }

            // --- Page 1 ---
            newPage()

            // Logo
            if let logo = UIImage(named: "IntegrityLogo") {
                let logoH: CGFloat = 50
                let logoW = logo.size.width / logo.size.height * logoH
                logo.draw(in: CGRect(x: (pageW - logoW) / 2, y: y, width: logoW, height: logoH))
                y += logoH + 6
            }

            // Title
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 18), .foregroundColor: orange
            ]
            let title = "IRS Vehicle Mileage Log — \(targetYear)"
            let titleSize = (title as NSString).size(withAttributes: titleAttrs)
            (title as NSString).draw(
                at: CGPoint(x: (pageW - titleSize.width) / 2, y: y),
                withAttributes: titleAttrs
            )
            y += titleSize.height + 4

            // Subtitle
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.gray
            ]
            let sub = "Business Mileage Record — Standard Mileage Rate: $\(String(format: "%.3f", settings.irsRate))/mile"
            let subSize = (sub as NSString).size(withAttributes: subAttrs)
            (sub as NSString).draw(
                at: CGPoint(x: (pageW - subSize.width) / 2, y: y),
                withAttributes: subAttrs
            )
            y += subSize.height + 4

            let dateGenAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.italicSystemFont(ofSize: 8), .foregroundColor: UIColor.gray
            ]
            let longDateFmt = DateFormatter()
            longDateFmt.dateStyle = .long
            let genStr = "Generated: \(longDateFmt.string(from: Date()))"
            let genSize = (genStr as NSString).size(withAttributes: dateGenAttrs)
            (genStr as NSString).draw(
                at: CGPoint(x: (pageW - genSize.width) / 2, y: y),
                withAttributes: dateGenAttrs
            )
            y += genSize.height + 6

            drawHLine(at: y, x: margin, width: contentW, color: orange, thickness: 2)
            y += 10

            // Taxpayer info box
            let infoAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.darkGray
            ]
            let boldInfoAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 10), .foregroundColor: UIColor.darkGray
            ]

            let infoBox = CGRect(x: margin, y: y, width: contentW, height: 50)
            UIColor(white: 0.97, alpha: 1).setFill()
            UIBezierPath(roundedRect: infoBox, cornerRadius: 6).fill()

            ("Taxpayer / Business Name: " as NSString).draw(at: CGPoint(x: margin + 8, y: y + 6), withAttributes: infoAttrs)
            (CompanyInfo.fullName as NSString).draw(at: CGPoint(x: margin + 160, y: y + 6), withAttributes: boldInfoAttrs)
            ("Vehicle Description:" as NSString).draw(at: CGPoint(x: margin + 8, y: y + 22), withAttributes: infoAttrs)
            ("Tax Year: \(targetYear)" as NSString).draw(at: CGPoint(x: margin + 350, y: y + 6), withAttributes: boldInfoAttrs)
            ("Business Purpose: Fence installation & estimating" as NSString).draw(at: CGPoint(x: margin + 8, y: y + 36), withAttributes: infoAttrs)
            y += 58

            // Summary box
            let sumBoxH: CGFloat = 44
            let sumBox = CGRect(x: margin, y: y, width: contentW, height: sumBoxH)
            orange.withAlphaComponent(0.08).setFill()
            let sumPath = UIBezierPath(roundedRect: sumBox, cornerRadius: 6)
            sumPath.fill()
            orange.setStroke()
            sumPath.lineWidth = 1
            sumPath.stroke()

            let sumLabelAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 11), .foregroundColor: orange
            ]
            let sumValAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 13), .foregroundColor: UIColor.darkGray
            ]

            let col1X = margin + 12
            let col2X = margin + contentW * 0.33
            let col3X = margin + contentW * 0.66

            ("Total Miles" as NSString).draw(at: CGPoint(x: col1X, y: y + 6), withAttributes: sumLabelAttrs)
            (String(format: "%.1f", totalMiles) as NSString).draw(at: CGPoint(x: col1X, y: y + 22), withAttributes: sumValAttrs)

            ("Total Trips" as NSString).draw(at: CGPoint(x: col2X, y: y + 6), withAttributes: sumLabelAttrs)
            ("\(trips.count)" as NSString).draw(at: CGPoint(x: col2X, y: y + 22), withAttributes: sumValAttrs)

            ("Tax Deduction" as NSString).draw(at: CGPoint(x: col3X, y: y + 6), withAttributes: sumLabelAttrs)
            let deductAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 13), .foregroundColor: UIColor.systemGreen
            ]
            (String(format: "$%.2f", totalDeduction) as NSString).draw(at: CGPoint(x: col3X, y: y + 22), withAttributes: deductAttrs)

            y += sumBoxH + 14

            // Trip table
            drawTableHeader(at: &y, margin: margin, contentW: contentW, orange: orange)

            let rowAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 8), .foregroundColor: UIColor.darkGray
            ]

            if trips.isEmpty {
                checkPage(20)
                ("No completed trips recorded for \(targetYear)" as NSString).draw(
                    at: CGPoint(x: margin + 8, y: y + 4), withAttributes: rowAttrs
                )
                y += 20
            }

            for (idx, trip) in trips.enumerated() {
                checkPage(16)

                if idx % 2 == 0 {
                    UIColor(white: 0.97, alpha: 1).setFill()
                    UIRectFill(CGRect(x: margin, y: y, width: contentW, height: 16))
                }

                let dateStr = dateFmt.string(from: trip.startDate)
                let startAddr = trip.startAddress.isEmpty ? "—" : String(trip.startAddress.prefix(28))
                let endAddr = trip.endAddress.isEmpty ? "—" : String(trip.endAddress.prefix(28))
                let miles = String(format: "%.1f", trip.distanceMiles)
                let deduct = String(format: "$%.2f", trip.distanceMiles * settings.irsRate)

                let colDate = margin + 4
                let colFrom = margin + 62
                let colTo = margin + 218
                let colMiles = margin + 380
                let colDeduct = margin + 430

                (dateStr as NSString).draw(at: CGPoint(x: colDate, y: y + 2), withAttributes: rowAttrs)
                (startAddr as NSString).draw(
                    in: CGRect(x: colFrom, y: y + 2, width: 150, height: 14),
                    withAttributes: rowAttrs
                )
                (endAddr as NSString).draw(
                    in: CGRect(x: colTo, y: y + 2, width: 155, height: 14),
                    withAttributes: rowAttrs
                )
                (miles as NSString).draw(at: CGPoint(x: colMiles, y: y + 2), withAttributes: rowAttrs)
                (deduct as NSString).draw(at: CGPoint(x: colDeduct, y: y + 2), withAttributes: rowAttrs)

                y += 16
            }

            // Monthly subtotals
            y += 10
            checkPage(30)
            drawHLine(at: y, x: margin, width: contentW, color: orange, thickness: 1)
            y += 8

            let monthFmt = DateFormatter()
            monthFmt.dateFormat = "MMMM"

            let grouped = Dictionary(grouping: trips) { cal.component(.month, from: $0.startDate) }
            let sortedMonths = grouped.keys.sorted()

            let monthHeaderAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 9), .foregroundColor: orange
            ]
            ("Monthly Summary" as NSString).draw(at: CGPoint(x: margin + 4, y: y), withAttributes: monthHeaderAttrs)
            y += 16

            let monthLabelAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.darkGray
            ]
            let monthBoldAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 9), .foregroundColor: UIColor.darkGray
            ]

            for month in sortedMonths {
                checkPage(14)
                let monthTrips = grouped[month] ?? []
                let monthMiles = monthTrips.reduce(0) { $0 + $1.distanceMiles }
                let monthDeduct = monthMiles * settings.irsRate

                var comps = DateComponents()
                comps.month = month
                let monthName = monthFmt.string(from: cal.date(from: comps) ?? Date())

                (monthName as NSString).draw(at: CGPoint(x: margin + 8, y: y), withAttributes: monthLabelAttrs)
                ("\(monthTrips.count) trips" as NSString).draw(at: CGPoint(x: margin + 120, y: y), withAttributes: monthLabelAttrs)
                (String(format: "%.1f mi", monthMiles) as NSString).draw(at: CGPoint(x: margin + 220, y: y), withAttributes: monthBoldAttrs)
                (String(format: "$%.2f", monthDeduct) as NSString).draw(at: CGPoint(x: margin + 330, y: y), withAttributes: monthBoldAttrs)
                y += 14
            }

            // Grand total line
            y += 4
            checkPage(20)
            drawHLine(at: y, x: margin, width: contentW, color: orange, thickness: 2)
            y += 6

            let grandAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 11), .foregroundColor: UIColor.darkGray
            ]
            ("ANNUAL TOTAL:" as NSString).draw(at: CGPoint(x: margin + 4, y: y), withAttributes: grandAttrs)
            (String(format: "%.1f miles", totalMiles) as NSString).draw(at: CGPoint(x: margin + 220, y: y), withAttributes: grandAttrs)

            let grandDeductAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 12), .foregroundColor: UIColor.systemGreen
            ]
            let grandDeductStr = String(format: "$%.2f", totalDeduction)
            let grandDeductSize = (grandDeductStr as NSString).size(withAttributes: grandDeductAttrs)
            (grandDeductStr as NSString).draw(
                at: CGPoint(x: margin + contentW - grandDeductSize.width - 4, y: y),
                withAttributes: grandDeductAttrs
            )
            y += 20

            // IRS note
            checkPage(40)
            let noteAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.italicSystemFont(ofSize: 7), .foregroundColor: UIColor.gray
            ]
            let notes = [
                "This log is for record-keeping purposes. Consult a tax professional for filing guidance.",
                "IRS requires: date, destination, business purpose, and miles for each trip.",
                "Standard mileage rate for \(targetYear): $\(String(format: "%.3f", settings.irsRate)) per mile. All trips logged as business use.",
            ]
            for note in notes {
                (note as NSString).draw(at: CGPoint(x: margin + 4, y: y), withAttributes: noteAttrs)
                y += 10
            }

            // Signature line
            y += 10
            checkPage(30)
            drawHLine(at: y, x: margin, width: 200, color: .darkGray, thickness: 0.5)
            ("Taxpayer Signature" as NSString).draw(at: CGPoint(x: margin, y: y + 4), withAttributes: noteAttrs)
            drawHLine(at: y, x: margin + 300, width: 140, color: .darkGray, thickness: 0.5)
            ("Date" as NSString).draw(at: CGPoint(x: margin + 300, y: y + 4), withAttributes: noteAttrs)

            drawFooter(ctx: ctx, pageW: pageW, pageH: pageH, margin: margin, contentW: contentW)
        }
    }

    private static func drawTableHeader(at y: inout CGFloat, margin: CGFloat, contentW: CGFloat, orange: UIColor) {
        let headerAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.boldSystemFont(ofSize: 8), .foregroundColor: UIColor.white
        ]
        let headerRect = CGRect(x: margin, y: y, width: contentW, height: 18)
        orange.setFill()
        UIBezierPath(roundedRect: headerRect, cornerRadius: 3).fill()

        let colDate = margin + 4
        let colFrom = margin + 62
        let colTo = margin + 218
        let colMiles = margin + 380
        let colDeduct = margin + 430

        ("Date" as NSString).draw(at: CGPoint(x: colDate, y: y + 3), withAttributes: headerAttrs)
        ("From" as NSString).draw(at: CGPoint(x: colFrom, y: y + 3), withAttributes: headerAttrs)
        ("To" as NSString).draw(at: CGPoint(x: colTo, y: y + 3), withAttributes: headerAttrs)
        ("Miles" as NSString).draw(at: CGPoint(x: colMiles, y: y + 3), withAttributes: headerAttrs)
        ("Deduction" as NSString).draw(at: CGPoint(x: colDeduct, y: y + 3), withAttributes: headerAttrs)
        y += 22
    }

    private static func drawFooter(ctx: UIGraphicsPDFRendererContext, pageW: CGFloat, pageH: CGFloat, margin: CGFloat, contentW: CGFloat) {
        let footerY = pageH - 30
        drawHLine(at: footerY, x: margin, width: contentW, color: UIColor.lightGray, thickness: 0.5)
        let footerAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.italicSystemFont(ofSize: 8), .foregroundColor: UIColor.gray
        ]
        let footer = "\(CompanyInfo.fullName) — IRS Vehicle Mileage Log"
        let footerSize = (footer as NSString).size(withAttributes: footerAttrs)
        (footer as NSString).draw(
            at: CGPoint(x: (pageW - footerSize.width) / 2, y: footerY + 6),
            withAttributes: footerAttrs
        )
    }

    private static func drawHLine(at y: CGFloat, x: CGFloat, width: CGFloat, color: UIColor, thickness: CGFloat) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: x, y: y))
        path.addLine(to: CGPoint(x: x + width, y: y))
        color.setStroke()
        path.lineWidth = thickness
        path.stroke()
    }
}
