import SwiftUI
import MapKit

struct LeadLocationMapView: View {
    let lead: Lead
    let allLeads: [Lead]
    @State private var geocoder = LeadGeocoder.shared
    @State private var position: MapCameraPosition = .automatic
    @State private var selectedPinID: UUID?
    @State private var detailLead: Lead?

    private let nearbyRadiusMeters: Double = 40_000 // ~25 miles

    private var selectedCoord: CLLocationCoordinate2D? {
        geocoder.coordinates[lead.id]
    }

    private var displayedLead: Lead {
        if let id = selectedPinID, let found = allLeads.first(where: { $0.id == id }) {
            return found
        }
        return lead
    }

    private var displayedCoord: CLLocationCoordinate2D? {
        geocoder.coordinates[displayedLead.id]
    }

    private struct NearbyPin: Identifiable {
        let id: UUID
        let name: String
        let coordinate: CLLocationCoordinate2D
        let isJob: Bool
    }

    private var allPins: [NearbyPin] {
        allLeads.compactMap { l in
            guard l.id != lead.id,
                  l.status != .lost,
                  !l.address.isEmpty,
                  let coord = geocoder.coordinates[l.id] else { return nil }
            return NearbyPin(id: l.id, name: l.name, coordinate: coord, isJob: l.entryType == .job)
        }
    }

    private var nearbyLeads: [Lead] {
        guard let center = selectedCoord else { return [] }
        let centerLoc = CLLocation(latitude: center.latitude, longitude: center.longitude)
        return allLeads.filter { other in
            guard other.id != lead.id,
                  other.status != .lost,
                  !other.address.isEmpty,
                  let coord = geocoder.coordinates[other.id] else { return false }
            let loc = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
            return centerLoc.distance(from: loc) <= nearbyRadiusMeters
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if selectedCoord != nil {
                Map(position: $position, selection: $selectedPinID, content: {
                    if let coord = selectedCoord {
                        Marker(lead.name,
                               systemImage: lead.entryType == .job ? "hammer.fill" : "person.fill",
                               coordinate: coord)
                            .tint(lead.entryType == .job ? .blue : Theme.orange)
                            .tag(lead.id)
                    }

                    ForEach(allPins) { pin in
                        Marker(pin.name,
                               systemImage: pin.isJob ? "hammer.fill" : "person.fill",
                               coordinate: pin.coordinate)
                            .tint(pin.isJob ? .blue.opacity(0.5) : Theme.orange.opacity(0.5))
                            .tag(pin.id)
                    }
                })
                .mapControls {
                    MapUserLocationButton()
                    MapCompass()
                    MapScaleView()
                }
                .mapStyle(.standard)
            } else {
                VStack(spacing: 16) {
                    ProgressView()
                    Text("Locating address...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            detailCard
        }
        .background(Theme.background)
        .navigationTitle(lead.entryType == .job ? "Job Location" : "Lead Location")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let coord = displayedCoord {
                    Button {
                        openInAppleMaps(coordinate: coord, name: displayedLead.name)
                    } label: {
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                            .foregroundStyle(.blue)
                    }
                }
            }
        }
        .onAppear {
            geocoder.geocode(lead: lead)
            for other in allLeads where other.id != lead.id && !other.address.isEmpty && other.status != .lost {
                geocoder.geocode(lead: other)
            }
            centerOnLead()
        }
        .onChange(of: geocoder.coordinates[lead.id] != nil) {
            centerOnLead()
        }
        .navigationDestination(item: $detailLead) { lead in
            LeadDetailView(lead: lead)
        }
    }

    private var detailCard: some View {
        let shown = displayedLead
        let isSelected = selectedPinID != nil && selectedPinID != lead.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: shown.entryType == .job ? "hammer.fill" : "person.fill")
                    .font(.title3)
                    .foregroundStyle(shown.entryType == .job ? .blue : Theme.orange)

                VStack(alignment: .leading, spacing: 2) {
                    Text(shown.name)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    if !shown.address.isEmpty {
                        Text(shown.address)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if let total = shown.estimateTotal, total > 0 {
                    Text("$\(total, specifier: "%.2f")")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(.green)
                }
            }

            HStack(spacing: 12) {
                if !shown.phone.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "phone.fill")
                            .font(.system(size: 10))
                        Text(shown.phone)
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }

                if !shown.fenceType.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "square.grid.3x3.topleft.filled")
                            .font(.system(size: 10))
                        Text(shown.fenceType)
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }

                if let date = shown.scheduledDate {
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                            .font(.system(size: 10))
                        Text(date.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if isSelected {
                    Text(shown.entryType == .job ? "Job" : "Lead")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(shown.entryType == .job ? .blue : Theme.orange)
                        .clipShape(Capsule())
                } else if !nearbyLeads.isEmpty {
                    Text("\(nearbyLeads.count) nearby")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            if !shown.notes.isEmpty {
                Text(shown.notes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(16)
        .background(Theme.cardBackground)
        .contentShape(Rectangle())
        .onTapGesture { detailLead = shown }
        .animation(.easeInOut(duration: 0.2), value: shown.id)
    }

    private func centerOnLead() {
        guard let coord = selectedCoord else { return }
        withAnimation {
            position = .region(MKCoordinateRegion(
                center: coord,
                latitudinalMeters: nearbyLeads.isEmpty ? 2000 : nearbyRadiusMeters,
                longitudinalMeters: nearbyLeads.isEmpty ? 2000 : nearbyRadiusMeters
            ))
        }
    }

    private func openInAppleMaps(coordinate: CLLocationCoordinate2D, name: String) {
        let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        mapItem.name = name
        mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}
