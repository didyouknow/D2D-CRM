import SwiftUI
import MapKit
import CoreLocation

struct AlternatePickLocationView: View {
    let initialCoordinate: CLLocationCoordinate2D
    let onPick: (CLLocationCoordinate2D) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var position: MapCameraPosition
    @State private var currentCoordinate: CLLocationCoordinate2D

    init(initialCoordinate: CLLocationCoordinate2D, onPick: @escaping (CLLocationCoordinate2D) -> Void) {
        self.initialCoordinate = initialCoordinate
        self.onPick = onPick
        _position = State(initialValue: .region(MKCoordinateRegion(center: initialCoordinate, span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02))))
        _currentCoordinate = State(initialValue: initialCoordinate)
    }

    var body: some View {
        ZStack(alignment: .center) {
            Map(position: $position) {
                UserAnnotation()
            }
            .onMapCameraChange { context in
                currentCoordinate = context.region.center
            }

            Image(systemName: "mappin.circle.fill")
                .font(.system(size: 28))
                .foregroundStyle(.red)
                .background(
                    Circle().fill(.ultraThinMaterial).frame(width: 36, height: 36)
                )
                .offset(y: -14)

            VStack {
                Spacer()
                HStack {
                    Button("Cancel") { dismiss() }
                    Spacer()
                    Button("Pick") {
                        onPick(currentCoordinate)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
            }
        }
        .navigationTitle("Pick Location")
    }
}

#Preview {
    AlternatePickLocationView(initialCoordinate: CLLocationCoordinate2D(latitude: 37.3349, longitude: -122.0090)) { _ in }
}
