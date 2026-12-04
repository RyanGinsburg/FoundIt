import SwiftUI
import MapKit

/// Opened from a chat: search for a Cornell building, then send it as the meeting spot.
struct CampusMapView: View {
    let onPick: (MKMapItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var selected: MKMapItem?
    @State private var searching = false
    @State private var position: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 42.4534, longitude: -76.4735),
        latitudinalMeters: 1800, longitudinalMeters: 1800))
    @State private var error: String?

    /// Common public meeting spots, shown before the user searches.
    private let suggestions = ["Willard Straight Hall", "Olin Library", "Ho Plaza",
                               "Duffield Hall", "Mann Library", "Barton Hall"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Map(position: $position) {
                    if let selected {
                        Marker(selected.name ?? "Meeting spot", coordinate: selected.location.coordinate)
                    }
                }
                .frame(height: 240)

                List {
                    if let error { Text(error).foregroundStyle(.red) }
                    if results.isEmpty && !searching {
                        Section("Popular meeting spots") {
                            ForEach(suggestions, id: \.self) { name in
                                Button(name) {
                                    query = name
                                    Task { await search(pickFirst: true) }
                                }
                            }
                        }
                    }
                    ForEach(results, id: \.self) { item in
                        Button {
                            select(item)
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(item.name ?? "Building").foregroundStyle(.primary)
                                    if let address = Self.address(of: item) {
                                        Text(address).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if selected == item { Image(systemName: "checkmark").foregroundStyle(Theme.primary) }
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search a building")
            .onSubmit(of: .search) { Task { await search(pickFirst: false) } }
            .navigationTitle("Meeting Spot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let selected {
                    Button {
                        onPick(selected)
                        dismiss()
                    } label: {
                        Text("Send \(selected.name ?? "this spot")")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.primary)
                    .padding()
                    .background(.bar)
                }
            }
        }
    }

    private func select(_ item: MKMapItem) {
        selected = item
        withAnimation {
            position = .region(MKCoordinateRegion(center: item.location.coordinate,
                                                  latitudinalMeters: 500, longitudinalMeters: 500))
        }
    }

    private func search(pickFirst: Bool) async {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        searching = true
        defer { searching = false }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query + " Cornell University Ithaca"
        do {
            results = try await MKLocalSearch(request: request).start().mapItems
            error = results.isEmpty ? "No places found" : nil
            if pickFirst, let first = results.first { select(first) }
        } catch {
            results = []
            self.error = "No places found"
        }
    }

    static func address(of item: MKMapItem) -> String? {
        item.address?.shortAddress ?? item.address?.fullAddress
    }

    /// The chat message sent for a chosen spot.
    static func meetingMessage(for item: MKMapItem) -> String {
        var text = "📍 Let's meet at \(item.name ?? "this spot")"
        if let address = address(of: item) { text += "\n\(address)" }
        return text
    }
}
