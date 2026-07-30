import SwiftUI
import MapKit
import CoreLocation

struct JobLocation: Codable, Identifiable {
    let id: UUID
    let customerName: String
    let address: String
    let latitude: Double
    let longitude: Double
    let date: Date
    let category: String
    let total: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

@Observable
class JobLocationStore {
    static let shared = JobLocationStore()
    var locations: [JobLocation] = []
    private let key = "jobLocations"

    init() { load() }

    func add(_ location: JobLocation) {
        locations.insert(location, at: 0)
        persist()
    }

    func delete(_ location: JobLocation) {
        locations.removeAll { $0.id == location.id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(locations) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([JobLocation].self, from: data) {
            locations = decoded
        }
    }
}

struct JobMapView: View {
    @State private var store = JobLocationStore.shared
    @State private var position: MapCameraPosition = .automatic
    @State private var selectedJob: JobLocation?
    @State private var showAddPin = false
    @State private var showList = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if store.locations.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "map.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.tertiary)
                    Text("No job pins yet")
                        .foregroundStyle(.secondary)
                    Text("Save estimates with an address to pin jobs on the map")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
            } else {
                Map(position: $position) {
                    ForEach(store.locations) { job in
                        Marker(job.customerName.isEmpty ? "Job" : job.customerName, coordinate: job.coordinate)
                            .tint(Theme.orange)
                    }
                }
                .mapStyle(.standard)
                .onTapGesture { _ in }
                .overlay(alignment: .top) {
                    if !store.locations.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(store.locations) { job in
                                    Button {
                                        selectedJob = job
                                    } label: {
                                        Text(job.customerName.isEmpty ? "Job" : job.customerName)
                                            .font(.caption)
                                            .fontWeight(.medium)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(.ultraThinMaterial)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                            .padding(.horizontal)
                            .padding(.top, 8)
                        }
                    }
                }
            }

            VStack(spacing: 12) {
                Button {
                    showList = true
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.body)
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Theme.orange)
                        .clipShape(Circle())
                        .shadow(radius: 4)
                }

                Button {
                    showAddPin = true
                } label: {
                    Image(systemName: "plus")
                        .font(.title3)
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Theme.orange)
                        .clipShape(Circle())
                        .shadow(radius: 4)
                }
            }
            .padding()
        }
        .navigationTitle("Job Map")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedJob) { job in
            JobPinDetailSheet(job: job, store: store)
        }
        .sheet(isPresented: $showAddPin) {
            AddJobPinSheet(store: store)
        }
        .sheet(isPresented: $showList) {
            JobListSheet(store: store) { job in
                selectedJob = nil
                withAnimation {
                    position = .camera(MapCamera(centerCoordinate: job.coordinate, distance: 2000))
                }
                showList = false
            }
        }
    }
}

struct JobPinDetailSheet: View {
    let job: JobLocation
    let store: JobLocationStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if !job.customerName.isEmpty {
                        LabeledRow(label: "Customer", value: job.customerName)
                    }
                    if !job.address.isEmpty {
                        LabeledRow(label: "Address", value: job.address)
                    }
                    LabeledRow(label: "Fence Type", value: job.category)
                    LabeledRow(label: "Total", value: String(format: "$%.2f", job.total))
                    LabeledRow(label: "Date", value: job.date.formatted(date: .abbreviated, time: .omitted))
                }

                Section {
                    if !job.address.isEmpty {
                        Button {
                            openInMaps(job)
                        } label: {
                            HStack {
                                Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                                    .foregroundStyle(.blue)
                                Text("Get Directions")
                            }
                        }
                    }

                    Button(role: .destructive) {
                        store.delete(job)
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: "trash")
                            Text("Remove Pin")
                        }
                    }
                }
            }
            .navigationTitle("Job Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func openInMaps(_ job: JobLocation) {
        let mapItem = MKMapItem(location: CLLocation(latitude: job.coordinate.latitude, longitude: job.coordinate.longitude), address: nil)
        mapItem.name = job.customerName.isEmpty ? "Job Site" : job.customerName
        mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}

struct AddJobPinSheet: View {
    let store: JobLocationStore
    @Environment(\.dismiss) private var dismiss
    @State private var customerName = ""
    @State private var address = ""
    @State private var category = ""
    @State private var totalText = ""
    @State private var isGeocoding = false
    @State private var geocodeError = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Job Details") {
                    TextField("Customer Name", text: $customerName)
                    TextField("Job Address", text: $address)
                    TextField("Fence Type (e.g. 6' Cedar Privacy)", text: $category)
                    TextField("Estimate Total", text: $totalText)
                        .keyboardType(.decimalPad)
                }

                if geocodeError {
                    Section {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text("Could not find that address. Check and try again.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Button {
                        geocodeAndSave()
                    } label: {
                        HStack {
                            Spacer()
                            if isGeocoding {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "mappin.and.ellipse")
                                    .foregroundStyle(.white)
                                Text("Pin Job")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.white)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(canSave ? Theme.orange : Color.gray)
                    .disabled(!canSave || isGeocoding)
                }
            }
            .navigationTitle("Add Job Pin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private var canSave: Bool {
        !address.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func geocodeAndSave() {
        isGeocoding = true
        geocodeError = false
        Task {
            do {
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = address
                let search = MKLocalSearch(request: request)
                let response = try await search.start()
                if let item = response.mapItems.first {
                    let coord = item.location.coordinate
                    let job = JobLocation(
                        id: UUID(),
                        customerName: customerName,
                        address: address,
                        latitude: coord.latitude,
                        longitude: coord.longitude,
                        date: Date(),
                        category: category,
                        total: Double(totalText) ?? 0
                    )
                    store.add(job)
                    dismiss()
                } else {
                    geocodeError = true
                }
            } catch {
                geocodeError = true
            }
            isGeocoding = false
        }
    }
}

struct JobListSheet: View {
    let store: JobLocationStore
    let onSelect: (JobLocation) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.locations) { job in
                    Button {
                        onSelect(job)
                    } label: {
                        HStack {
                            Image(systemName: "mappin.circle.fill")
                                .foregroundStyle(Theme.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(job.customerName.isEmpty ? "Unnamed Job" : job.customerName)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.primary)
                                if !job.address.isEmpty {
                                    Text(job.address)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Text(String(format: "$%.0f", job.total))
                                .font(.caption)
                                .foregroundStyle(Theme.orange)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            store.delete(job)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle("All Jobs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
