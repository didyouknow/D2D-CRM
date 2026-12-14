import SwiftUI
import MapKit

struct HailControls: View {
    @ObservedObject var layer: HailLayer
    @Binding var position: MapCameraPosition
    @Environment(\.scenePhase) private var phase
    @State private var detailed = false
    var standalone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if standalone {
                    Label("Stormey", systemImage: "cloud.hail.fill")
                        .font(.headline)
                    Spacer()
                } else {
                    Button {
                        layer.enabled.toggle()
                        detailed = layer.enabled
                    } label: {
                        Label(layer.enabled ? "Hail on" : "Hail", systemImage: "cloud.hail.fill")
                            .font(.headline)
                    }
                    .accessibilityLabel(layer.enabled ? "Hide hail layer" : "Show hail layer")
                }
                if layer.enabled {
                    if layer.loading { ProgressView().controlSize(.small) }
                    Button { layer.refresh += 1 } label: {
                        Image(systemName: "arrow.clockwise")
                    }.accessibilityLabel("Refresh NOAA scan").disabled(layer.loading)
                    Button { detailed.toggle() } label: {
                        Image(systemName: detailed ? "chevron.up" : "slider.horizontal.3")
                    }.accessibilityLabel("Hail settings")
                }
            }
            .buttonStyle(.borderless)
            .controlSize(.large)
            if layer.enabled {
                if let frame = layer.frame, frame.window == layer.window {
                    TimelineView(.periodic(from: .now, by: 60)) { tick in
                        let late = tick.date.timeIntervalSince(frame.date) > max(600, frame.window.interval * 2)
                        Text("\(late ? "Stale • " : "")\(frame.window.name) · \(frame.date.formatted(date: .abbreviated, time: .shortened))")
                            .foregroundStyle(late ? Color.orange : Color.secondary)
                    }.font(.caption.weight(.medium))
                    if layer.simplified {
                        Text("Peak cells only · Zoom in for full coverage").font(.caption)
                    } else if layer.patches.isEmpty {
                        Text("No cells above filter in view").font(.caption)
                    }
                }
                if let warning = layer.warning {
                    Text(warning).font(.caption.bold()).foregroundStyle(.orange)
                }
                if detailed || standalone {
                    HStack(spacing: 2) {
                        ForEach(HailLayer.levels.indices, id: \.self) { i in
                            VStack(spacing: 3) {
                                Capsule().fill(HailLayer.colors[i]).frame(height: 5)
                                Text(HailLayer.levels[i], format: .number)
                                    .font(.caption2.monospacedDigit()).minimumScaleFactor(0.65)
                            }
                            .opacity(HailLayer.levels[i] >= layer.minimum ? 1 : 0.3)
                        }
                    }.accessibilityLabel("Estimated diameter in inches")
                }
                if detailed {
                    Picker("Time window", selection: $layer.window) {
                        ForEach(HailWindow.allCases, id: \.self) { period in
                            Text(period.name).tag(period)
                        }
                    }.pickerStyle(.segmented)
                    HStack {
                        Picker("Minimum", selection: $layer.minimum) {
                            ForEach(HailLayer.levels, id: \.self) { size in
                                Text("\(size.formatted())″+").tag(size)
                            }
                        }.pickerStyle(.menu)
                        Spacer()
                        Button("Find peak") {
                            if let peak = layer.frame?.peak {
                                layer.minimum = 0.5
                                position = .region(.init(center: peak, span: .init(latitudeDelta: 0.7, longitudeDelta: 0.7)))
                                detailed = false
                            }
                        }.disabled(layer.frame?.indices.isEmpty != false)
                    }.font(.subheadline)
                    HStack {
                        Image(systemName: "circle.lefthalf.filled")
                        Slider(value: $layer.opacity, in: 0.1...1).accessibilityLabel("Hail opacity")
                        Text(layer.opacity, format: .percent.precision(.fractionLength(0)))
                            .font(.caption.monospacedDigit())
                    }
                    Text("NOAA MRMS · Estimated maximum diameter in inches on a roughly 1 km grid. Ground conditions may differ.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(13)
        .frame(maxWidth: layer.enabled ? 345 : nil, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 9, y: 4)
        .task(id: layer.token + String(describing: phase)) {
            if phase == .active { await layer.run() }
        }
    }
}
