import SwiftUI
import MapKit

struct CampusMapView: View {
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var selected: MKMapItem?
    @State private var position: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 42.4534, longitude: -76.4735),
        latitudinalMeters: 1800, longitudinalMeters: 1800))
    @State private var error: String?
    var body: some View {
        NavigationStack {
            VStack {
                Map(position: $position) {
                    if let selected {
                        Marker(selected.name ?? "Meeting place", coordinate: selected.placemark.coordinate)
                    }
                }
                .frame(minHeight: 220)
                Text("Where do you want to meet?").font(.headline)
                TextField("Search a building", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal)
                    .onSubmit { Task { await search() } }
                Button("Search") { Task { await search() } }
                if let error { Text(error).foregroundStyle(.red) }
                List(results, id: \.self) { item in
                    Button {
                        selected = item
                        position = .region(MKCoordinateRegion(center: item.placemark.coordinate,
                            latitudinalMeters: 500, longitudinalMeters: 500))
                    } label: {
                        HStack {
                            Text(item.name ?? "Building")
                            Spacer()
                            if selected == item { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
            .navigationTitle("Map")
        }
    }
    private func search() async {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query + " Cornell University Ithaca"
        do {
            results = try await MKLocalSearch(request: request).start().mapItems
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
