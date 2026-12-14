import SwiftUI
import MapKit
import CoreLocation

@main
struct StormeyApp: App {
    var body: some Scene {
        WindowGroup { StormMap() }
    }
}

struct StormMap: View {
    @StateObject private var hail = HailLayer()
    @State private var position: MapCameraPosition = .region(.init(
        center: .init(latitude: 38, longitude: -97),
        span: .init(latitudeDelta: 33, longitudeDelta: 62)))
    @State private var query = ""
    @State private var searchError: String?
    @State private var request: Task<Void, Never>?
    @State private var center = CLLocationCoordinate2D(latitude: 38, longitude: -97)
    @State private var locationManager = CLLocationManager()
    @State private var satellite = false
    @FocusState private var editing: Bool

    var body: some View {
        Map(position: $position) {
            ForEach(hail.patches) { patch in
                MapPolygon(coordinates: patch.corners)
                    .foregroundStyle(HailLayer.colors[patch.band].opacity(hail.opacity))
            }
            UserAnnotation()
        }
        .mapStyle(satellite ? MapStyle.hybrid : MapStyle.standard)
        .onMapCameraChange { context in
            center = context.region.center
            hail.visible(context.region)
        }
        .overlay {
            Image(systemName: "scope").font(.title).foregroundStyle(.primary)
                .padding(4).background(.thinMaterial, in: Circle()).allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .top) {
            HailControls(layer: hail, position: $position, standalone: true).padding(12)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                HStack {
                    Label(hail.frame?.reading(center) ?? "Center estimate unavailable", systemImage: "scope")
                        .font(.subheadline.bold())
                    Spacer()
                    Button { satellite.toggle() } label: {
                        Image(systemName: satellite ? "map" : "globe.americas.fill")
                    }.accessibilityLabel("Switch map style")
                    Button {
                        locationManager.requestWhenInUseAuthorization()
                        position = .userLocation(fallback: .region(.init(center: center, span: .init(latitudeDelta: 1, longitudeDelta: 1))))
                    } label: { Image(systemName: "location.fill") }.accessibilityLabel("My location")
                }
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("City, ZIP or street address", text: $query)
                        .focused($editing).submitLabel(.search).onSubmit(search)
                    if !query.isEmpty {
                        Button { query = ""; searchError = nil; request?.cancel() } label: {
                            Image(systemName: "xmark.circle.fill")
                        }.accessibilityLabel("Clear search")
                    }
                }.padding(12).background(.quaternary, in: Capsule())
                if let searchError { Text(searchError).font(.caption) }
            }
            .padding().frame(maxWidth: 500)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24)).padding(12)
        }
        .onAppear { hail.enabled = true }
        .onDisappear { request?.cancel() }
    }

    private func search() {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        editing = false
        searchError = nil
        request?.cancel()
        let options = MKLocalSearch.Request()
        options.naturalLanguageQuery = query
        request = Task {
            do {
                let response = try await MKLocalSearch(request: options).start()
                guard !Task.isCancelled else { return }
                guard let match = response.mapItems.first else { searchError = "No matching location"; return }
                query = match.name ?? query
                position = .region(.init(center: match.location.coordinate,
                                         span: .init(latitudeDelta: 0.16, longitudeDelta: 0.16)))
            } catch {
                if !Task.isCancelled { searchError = "Search unavailable. Try a city and state." }
            }
        }
    }
}
