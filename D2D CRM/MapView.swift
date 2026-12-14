import SwiftUI
import MapKit
import UniformTypeIdentifiers
import CoreLocation

struct MapView: View {
    @EnvironmentObject private var store: LeadRepositoryStore
    @StateObject private var hail = HailLayer()
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var selectedStatus: LeadStatus? = nil
    @State private var showingAddSheet = false
    @StateObject private var locationAuth = LocationAuthorization()
    @State private var hasCenteredOnUser = false
    @State private var draggingLeadID: UUID? = nil
    @State private var newName = ""
    @State private var newAddress = ""
    @State private var newLatText = ""
    @State private var newLngText = ""
    @State private var newPhone = ""
    @State private var newEmail = ""
    @State private var newNotes = ""
    @State private var newStatus: LeadStatus = .new
    @State private var showingPicker = false
    @State private var selectedLead: Lead? = nil
    @State private var showingLeadSheet = false

    @Environment(\.openURL) private var openURL
    @State private var showingPhoneActions = false
    @State private var pendingPhoneNumber: String? = nil
    @State private var showingFileImporter = false
    @State private var attachments: [URL] = []
    @State private var locationFetcher: LocationFetcher? = nil

    private var displayedLeads: [Lead] {
        if let s = selectedStatus {
            return store.leads.filter { $0.status == s }
        } else {
            return store.leads
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Map(position: $mapPosition) {
                ForEach(hail.patches) { patch in
                    MapPolygon(coordinates: patch.corners)
                        .foregroundStyle(HailLayer.colors[patch.band].opacity(hail.opacity))
                }
                UserAnnotation()
                ForEach(displayedLeads, id: \.id) { lead in
                    annotation(for: lead)
                }
            }
            .onMapCameraChange { context in hail.visible(context.region) }
            .overlay(alignment: .topLeading) {
                HailControls(layer: hail, position: $mapPosition)
                    .padding(.leading, 12).padding(.top, 8).padding(.trailing, 54)
            }
            .mapControls {
                MapUserLocationButton()
                    .onTapGesture {
                        centerOnCurrentLocation()
                    }
            }
            .onAppear {
                locationAuth.requestWhenInUse()
                centerOnCurrentLocation()
                if !hasCenteredOnUser {
                    centerOnFirstLeadIfNeeded()
                }
            }
            .onChange(of: locationAuth.currentLocation) { oldValue, newValue in
                guard !hasCenteredOnUser, let loc = newValue else { return }
                let region = MKCoordinateRegion(
                    center: loc.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.2, longitudeDelta: 0.2)
                )
                mapPosition = .region(region)
                hasCenteredOnUser = true
            }

            VStack(spacing: 12) {
                Button(action: { showingAddSheet = true }) {
                    Image(systemName: "plus")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding()
                        .background(Circle().fill(.blue))
                        .shadow(radius: 6)
                }
                .accessibilityLabel("Add Client")
            }
            .padding()
        }
        .sheet(isPresented: $showingAddSheet) {
            NavigationStack {
                Form {
                    Section("Details") {
                        TextField("Name", text: $newName)
                        TextField("Address", text: $newAddress)
                        Picker("Status", selection: $newStatus) {
                            ForEach(LeadStatus.allCases, id: \.self) { status in
                                Text(status.title).tag(status)
                            }
                        }
                    }
                    Section("Location") {
                        TextField("Latitude", text: $newLatText)
#if os(iOS) || os(visionOS)
                            .keyboardType(.decimalPad)
#endif
                        TextField("Longitude", text: $newLngText)
#if os(iOS) || os(visionOS)
                            .keyboardType(.decimalPad)
#endif
                        Button {
                            showingPicker = true
                        } label: {
                            Label("Pick on Map", systemImage: "mappin.and.ellipse")
                        }
                    }
                    Section("Contact") {
                        TextField("Phone", text: $newPhone)
#if os(iOS) || os(visionOS)
                            .keyboardType(.phonePad)
#endif
                        TextField("Email", text: $newEmail)
#if os(iOS) || os(visionOS)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
#endif
                    }
                    Section("Notes") {
                        TextField("Notes", text: $newNotes)
                    }
                }
                .navigationTitle("New Lead")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showingAddSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { saveNewLead() }
                            .disabled(newAddress.isEmpty || Double(newLatText) == nil || Double(newLngText) == nil)
                    }
                }
            }
        }
        .sheet(isPresented: $showingPicker) {
            let lat = Double(newLatText) ?? 37.3349
            let lng = Double(newLngText) ?? -122.0090
            PickLocationView(initialCoordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng)) { coord in
                newLatText = String(coord.latitude)
                newLngText = String(coord.longitude)
                reverseGeocodeAndUpdateNewAddress(coord)
            }
        }
        .sheet(item: $selectedLead) { lead in
            NavigationStack {
                Form {
                    Section("Overview") {
                        Text(lead.name.isEmpty ? lead.address : lead.name)
                            .font(.headline)
                        HStack {
                            Text("Status:")
                            Text(lead.status.title).bold()
                        }
                    }
                    if hail.enabled, let scan = hail.frame, scan.window == hail.window {
                        Section("NOAA hail estimate") {
                            Text(scan.reading(coordinate(for: lead)))
                            Text("\(scan.window.name) · \(scan.date.formatted()) · ~1 km grid")
                                .font(.caption).foregroundStyle(.secondary)
                            if let warning = hail.warning { Text(warning).foregroundStyle(.orange) }
                        }
                    }
                    Section("Contact") {
                        Button {
                            openInMaps(lead)
                        } label: {
                            Label(lead.address, systemImage: "map")
                        }
                        Button {
                            pendingPhoneNumber = lead.phone
                            showingPhoneActions = true
                        } label: {
                            Label(lead.phone.isEmpty ? "No Phone" : lead.phone, systemImage: "phone")
                        }
                        .disabled(lead.phone.isEmpty)
                        Button {
                            composeEmail(to: lead.email)
                        } label: {
                            Label(lead.email.isEmpty ? "No Email" : lead.email, systemImage: "envelope")
                        }
                        .disabled(lead.email.isEmpty)
                    }
                    Section("Attachments") {
                        if attachments.isEmpty {
                            Text("No attachments yet")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(attachments, id: \.self) { url in
                                HStack {
                                    Image(systemName: iconName(for: url))
                                    Text(url.lastPathComponent)
                                        .lineLimit(1)
                                }
                            }
                        }
                        Button {
                            showingFileImporter = true
                        } label: {
                            Label("Upload Documents", systemImage: "paperclip")
                        }
                    }
                }
                .navigationTitle("Lead")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Edit") {
                            // Populate form from the selected lead and open the add/edit sheet
                            newName = lead.name
                            newAddress = lead.address
                            newLatText = String(lead.lat)
                            newLngText = String(lead.lng)
                            newPhone = lead.phone
                            newEmail = lead.email
                            newNotes = lead.notes
                            newStatus = lead.status
                            showingAddSheet = true
                        }
                    }
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { selectedLead = nil }
                    }
                }
                .confirmationDialog("Contact", isPresented: $showingPhoneActions, titleVisibility: .visible) {
                    if let number = pendingPhoneNumber {
                        Button("Call \(number)") { call(number) }
                        Button("Text \(number)") { text(number) }
                    }
                    Button("Cancel", role: .cancel) {}
                }
                .fileImporter(isPresented: $showingFileImporter, allowedContentTypes: [UTType.image, UTType.png, UTType.jpeg, UTType.heic, UTType.pdf], allowsMultipleSelection: true) { result in
                    switch result {
                    case .success(let urls):
                        attachments.append(contentsOf: urls)
                    case .failure:
                        break
                    }
                }
            }
        }
        .navigationTitle("Map")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                FilterMenu(selectedStatus: $selectedStatus)
            }
        }
    }

    private func annotationTitle(for lead: Lead) -> String {
        lead.name.isEmpty ? lead.address : lead.name
    }

    private func coordinate(for lead: Lead) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lead.lat, longitude: lead.lng)
    }

    private func annotation(for lead: Lead) -> some MapContent {
        Annotation(annotationTitle(for: lead), coordinate: coordinate(for: lead)) {
            DraggableAnnotation(
                lead: lead,
                isDragging: draggingLeadID == lead.id,
                onDrag: { (updatedCoord: CLLocationCoordinate2D, isDragging: Bool) in
                    if isDragging {
                        draggingLeadID = lead.id
                    } else {
                        draggingLeadID = nil
                        updateLeadLocationAndAddress(for: lead, to: updatedCoord)
                    }
                },
                onQuickSet: { (status: LeadStatus) in
                    quickSet(status, for: lead)
                }
            )
            .onTapGesture { selectedLead = lead }
        }
    }

    private struct LeadPin: View {
        let status: LeadStatus
        let onQuickSet: (LeadStatus) -> Void

        var body: some View {
            Circle()
                .fill(MapView.pinColor(for: status))
                .frame(width: 12, height: 12)
                .contextMenu {
                    Button("Qualified") { onQuickSet(.qualified) }
                    Button("Contacted") { onQuickSet(.contacted) }
                    Button("Won") { onQuickSet(.won) }
                    Divider()
                    Button("New") { onQuickSet(.new) }
                    Button("Lost") { onQuickSet(.lost) }
                }
        }
    }

    private struct DraggableAnnotation: View {
        let lead: Lead
        let isDragging: Bool
        let onDrag: (CLLocationCoordinate2D, Bool) -> Void
        let onQuickSet: (LeadStatus) -> Void

        @State private var dragOffset: CGSize = .zero
        @State private var currentCoordinate: CLLocationCoordinate2D

        init(lead: Lead, isDragging: Bool, onDrag: @escaping (CLLocationCoordinate2D, Bool) -> Void, onQuickSet: @escaping (LeadStatus) -> Void) {
            self.lead = lead
            self.isDragging = isDragging
            self.onDrag = onDrag
            self.onQuickSet = onQuickSet
            _currentCoordinate = State(initialValue: CLLocationCoordinate2D(latitude: lead.lat, longitude: lead.lng))
        }

        var body: some View {
            LeadPin(status: lead.status) { status in
                onQuickSet(status)
            }
            .scaleEffect(isDragging ? 1.6 : 1.0)
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        dragOffset = value.translation
                        if let newCoord = coordinateFromDrag(translation: dragOffset) {
                            currentCoordinate = newCoord
                            onDrag(newCoord, true)
                        }
                    }
                    .onEnded { _ in
                        dragOffset = .zero
                        onDrag(currentCoordinate, false)
                    }
            )
        }

        private func coordinateFromDrag(translation: CGSize) -> CLLocationCoordinate2D? {
            let latitudeOffset = Double(-translation.height) * 0.0001
            let longitudeOffset = Double(translation.width) * 0.0001
            let newLat = lead.lat + latitudeOffset
            let newLng = lead.lng + longitudeOffset
            guard (-90...90).contains(newLat), (-180...180).contains(newLng) else { return nil }
            return CLLocationCoordinate2D(latitude: newLat, longitude: newLng)
        }
    }
    
    private struct FilterMenu: View {
        @Binding var selectedStatus: LeadStatus?

        var body: some View {
            Menu {
                Button("All") { selectedStatus = nil }
                Divider()
                ForEach(LeadStatus.allCases, id: \.self) { status in
                    Button(status.title) { selectedStatus = status }
                }
            } label: {
                Label("Filter", systemImage: "line.3.horizontal.decrease.circle")
            }
        }
    }

    private final class LocationFetcher: NSObject, CLLocationManagerDelegate {
        private let manager = CLLocationManager()
        private let completion: (CLLocation) -> Void

        init(completion: @escaping (CLLocation) -> Void) {
            self.completion = completion
            super.init()
            manager.delegate = self
        }

        func start() {
            let status = manager.authorizationStatus
            if status == .notDetermined {
                manager.requestWhenInUseAuthorization()
            }
            manager.requestLocation()
        }

        func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus) {
            switch status {
            case .authorizedAlways, .authorizedWhenInUse:
                manager.requestLocation()
            default:
                break
            }
        }

        func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
            if let loc = locations.first {
                completion(loc)
            }
        }

        func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
            // Ignore for now; caller can provide fallback behavior
        }
    }

    private func centerOnCurrentLocation() {
        guard !hasCenteredOnUser else { return }
        locationFetcher = LocationFetcher { loc in
            DispatchQueue.main.async {
                let region = MKCoordinateRegion(
                    center: loc.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.2, longitudeDelta: 0.2)
                )
                mapPosition = .region(region)
                hasCenteredOnUser = true
                locationFetcher = nil
            }
        }
        locationFetcher?.start()
    }

    private func centerOnFirstLeadIfNeeded() {
        guard let first = store.leads.first else { return }
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: first.lat, longitude: first.lng),
            span: MKCoordinateSpan(latitudeDelta: 0.2, longitudeDelta: 0.2)
        )
        mapPosition = .region(region)
    }

    private func quickSet(_ status: LeadStatus, for lead: Lead) {
        var updated = lead
        updated.status = status
        Task {
            await store.update(updated)
            await MainActor.run { Haptics.change() }
        }
    }

    private func saveNewLead() {
        guard let lat = Double(newLatText), let lng = Double(newLngText) else { return }
        let lead = Lead(
            id: UUID(),
            address: newAddress,
            lat: lat,
            lng: lng,
            status: newStatus,
            name: newName,
            phone: newPhone,
            email: newEmail,
            notes: newNotes,
            createdAt: Date()
        )
        Task {
            await store.add(lead)
            await MainActor.run { Haptics.change() }
        }
        // Reset fields
        newName = ""
        newAddress = ""
        newLatText = ""
        newLngText = ""
        newPhone = ""
        newEmail = ""
        newNotes = ""
        newStatus = .new
        showingAddSheet = false
    }

    private func openInMaps(_ lead: Lead) {
        let location = CLLocation(latitude: lead.lat, longitude: lead.lng)
        let item: MKMapItem
        if #available(iOS 26.0, *) {
            item = MKMapItem(location: location, address: nil)
        } else {
            let placemark = MKPlacemark(coordinate: location.coordinate)
            item = MKMapItem(placemark: placemark)
        }
        item.name = lead.name.isEmpty ? lead.address : lead.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }

    private func call(_ number: String) {
        guard let url = URL(string: "tel://\(number.filter(\.isNumber))") else { return }
        openURL(url)
    }

    private func text(_ number: String) {
        guard let url = URL(string: "sms://\(number.filter(\.isNumber))") else { return }
        openURL(url)
    }

    private func composeEmail(to address: String) {
        guard !address.isEmpty, let url = URL(string: "mailto:\(address)") else { return }
        openURL(url)
    }

    private func iconName(for url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        if ["jpg", "jpeg", "png", "heic", "heif"].contains(ext) { return "photo" }
        if ext == "pdf" { return "doc.richtext" }
        return "doc"
    }

    private static func pinColor(for status: LeadStatus) -> Color {
        switch status {
        case .lost: return .red
        case .qualified: return .blue
        case .contacted: return .green
        case .won: return .purple
        case .new: return .gray
        }
    }

    private func updateLeadLocationAndAddress(for lead: Lead, to coordinate: CLLocationCoordinate2D) {
        if #available(iOS 26.0, *) {
            // Avoid deprecated CLGeocoder on iOS 26+. Update the coordinates and keep the existing address.
            var updated = lead
            updated.lat = coordinate.latitude
            updated.lng = coordinate.longitude
            // Optionally leave address unchanged or implement MKReverseGeocodingRequest here.
            Task {
                await store.update(updated)
                await MainActor.run { Haptics.change() }
            }
        } else {
            let geocoder = CLGeocoder()
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            geocoder.reverseGeocodeLocation(location) { placemarks, error in
                var newAddress = lead.address
                if let placemark = placemarks?.first {
                    var lines: [String] = []
                    if let name = placemark.name { lines.append(name) }
                    if let thoroughfare = placemark.thoroughfare { lines.append(thoroughfare) }
                    if let locality = placemark.locality { lines.append(locality) }
                    if let administrativeArea = placemark.administrativeArea { lines.append(administrativeArea) }
                    if let postalCode = placemark.postalCode { lines.append(postalCode) }
                    newAddress = lines.joined(separator: ", ")
                }
                var updated = lead
                updated.lat = coordinate.latitude
                updated.lng = coordinate.longitude
                updated.address = newAddress
                Task {
                    await store.update(updated)
                    await MainActor.run { Haptics.change() }
                }
            }
        }
    }

    private func reverseGeocodeAndUpdateNewAddress(_ coordinate: CLLocationCoordinate2D) {
        if #available(iOS 26.0, *) {
            // Avoid deprecated CLGeocoder on iOS 26+. Skipping reverse geocoding here.
            // Keep the address unchanged on iOS 26+, or implement MKReverseGeocodingRequest if desired.
        } else {
            let geocoder = CLGeocoder()
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            geocoder.reverseGeocodeLocation(location) { placemarks, error in
                var updatedAddress = ""
                if let placemark = placemarks?.first {
                    var lines: [String] = []
                    if let name = placemark.name { lines.append(name) }
                    if let thoroughfare = placemark.thoroughfare { lines.append(thoroughfare) }
                    if let locality = placemark.locality { lines.append(locality) }
                    if let administrativeArea = placemark.administrativeArea { lines.append(administrativeArea) }
                    if let postalCode = placemark.postalCode { lines.append(postalCode) }
                    updatedAddress = lines.joined(separator: ", ")
                }
                if !updatedAddress.isEmpty {
                    DispatchQueue.main.async {
                        newAddress = updatedAddress
                    }
                }
            }
        }
    }
}

/*
 Important:
 To enable location services permission prompt and usage, make sure your Info.plist file
 includes the key:
 
    NSLocationWhenInUseUsageDescription
 
 with a suitable description string like:
 
    "This app requires access to your location to show your position on the map."
 */

#Preview {
    let store = LeadRepositoryStore(backend: InMemoryLeadRepository())
    return NavigationStack { MapView() }
        .environmentObject(store)
}

