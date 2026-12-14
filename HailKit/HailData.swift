import Foundation
import MapKit
import SwiftUI
import Combine

nonisolated enum HailWindow: Int, CaseIterable, Sendable {
    case latest = 28, hour = 30, day = 34

    var name: String {
        switch self {
        case .latest: "Latest"
        case .hour: "1 hour"
        case .day: "24 hours"
        }
    }

    var product: String {
        switch self {
        case .latest: "MESH"
        case .hour: "MESH_Max_60min"
        case .day: "MESH_Max_1440min"
        }
    }

    var interval: TimeInterval { self == .day ? 1800 : 120 }
}

nonisolated struct HailFrame: Sendable {
    let grid: [Int16]
    let indices: [Int32]
    let date: Date
    let window: HailWindow

    static func decode(_ data: Data, for window: HailWindow) throws -> Self {
        let count = 7000 * 3500
        var grid = [Int16](repeating: 0, count: count)
        var utc = [Int32](repeating: 0, count: 6)
        let success = data.withUnsafeBytes { bytes in
            mesh_decode(bytes.bindMemory(to: UInt8.self).baseAddress, data.count,
                        Int32(window.rawValue), &grid, count, &utc)
        }
        guard success == 1 else { throw URLError(.cannotDecodeContentData) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let ts = utc.map { Int($0) }
        let parts = DateComponents(year: ts[0], month: ts[1], day: ts[2],
                                   hour: ts[3], minute: ts[4], second: ts[5])
        guard let date = calendar.date(from: parts), parts.isValidDate(in: calendar),
              date.timeIntervalSinceNow < 600 else { throw URLError(.badServerResponse) }
        let n = mesh_indices(grid, count, nil, 0)
        var indices = [Int32](repeating: 0, count: n)
        if n > 0 { _ = mesh_indices(grid, count, &indices, n) }
        return Self(grid: grid, indices: indices, date: date, window: window)
    }

    func reading(_ point: CLLocationCoordinate2D) -> String {
        guard point.latitude > 20, point.latitude <= 55,
              point.longitude >= -130, point.longitude < -60 else { return "Outside grid" }
        let x = min(6999, Int((point.longitude + 130) * 100))
        let y = min(3499, Int((55 - point.latitude) * 100))
        let value = grid[y * 7000 + x]
        if value < 0 { return "No data" }
        return value == 0 ? "No hail indicated" : String(format: "%.2f″ estimated", Double(value) / 254)
    }

    var peak: CLLocationCoordinate2D? {
        guard let i = indices.max(by: { grid[Int($0)] < grid[Int($1)] }) else { return nil }
        return .init(latitude: 54.995 - Double(i / 7000) / 100,
                     longitude: -129.995 + Double(i % 7000) / 100)
    }
}

actor HailSource {
    static let shared = HailSource()

    func load(_ window: HailWindow, cached: Bool) async throws -> HailFrame {
        let product = window.product
        let file = URL.cachesDirectory.appending(path: product + ".grib2.gz")
        let data: Data
        if cached {
            data = try Data(contentsOf: file)
        } else {
            let url = URL(string: "https://mrms.ncep.noaa.gov/2D/\(product)/MRMS_\(product).latest.grib2.gz")!
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
            let (bytes, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            data = bytes
        }
        try Task.checkCancellation()
        let frame = try HailFrame.decode(data, for: window)
        try Task.checkCancellation()
        if !cached { try? data.write(to: file, options: .atomic) }
        return frame
    }
}

struct HailPatch: Identifiable {
    let id: Int
    let band: Int
    let corners: [CLLocationCoordinate2D]
}

@MainActor
final class HailLayer: ObservableObject {
    static let levels = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.75]
    static let colors: [Color] = [.cyan, .green, .yellow, .orange, .red, .pink, .purple, .indigo]
    @Published var enabled = false
    @Published var window = HailWindow.day {
        didSet {
            if oldValue != window { frame = nil; patches = []; warning = nil }
        }
    }
    @Published var opacity = 0.64
    @Published var minimum = 1.0 { didSet { rebuild() } }
    @Published var refresh = 0
    @Published private(set) var frame: HailFrame?
    @Published private(set) var loading = false
    @Published private(set) var warning: String?
    @Published private(set) var patches: [HailPatch] = []
    @Published private(set) var simplified = false
    private var region = MKCoordinateRegion(center: .init(latitude: 38, longitude: -97),
                                            span: .init(latitudeDelta: 40, longitudeDelta: 75))
    var token: String { "\(enabled)-\(window.rawValue)-\(refresh)" }

    func run() async {
        let selected = window
        warning = nil
        loading = false
        if !enabled || frame?.window != selected { frame = nil; rebuild() }
        guard enabled else { return }
        if frame == nil, let cache = try? await HailSource.shared.load(selected, cached: true) {
            guard !Task.isCancelled else { return }
            frame = cache
            warning = "Saved scan"
            rebuild()
        }
        while !Task.isCancelled {
            loading = true
            do {
                let result = try await HailSource.shared.load(selected, cached: false)
                try Task.checkCancellation()
                if result.date >= (frame?.date ?? .distantPast) {
                    frame = result
                    rebuild()
                    warning = nil
                } else { warning = "Older response • saved scan" }
            } catch {
                guard !Task.isCancelled else { return }
                warning = frame == nil ? "NOAA unavailable • retry" : "Update failed • saved scan"
            }
            loading = false
            do { try await Task.sleep(for: .seconds(selected.interval)) } catch { return }
        }
    }

    func visible(_ newRegion: MKCoordinateRegion) {
        region = newRegion
        rebuild()
    }

    // Keep only the strongest actual cell in each overview bucket. Never expand
    // a peak estimate to fill a larger area. Address lookups use the source grid.
    private func rebuild() {
        simplified = false
        guard enabled, let frame else { patches = []; return }
        let width = max(1, region.span.longitudeDelta * 100)
        let height = max(1, region.span.latitudeDelta * 100)
        let cx = (region.center.longitude + 130) * 100
        let cy = (55 - region.center.latitude) * 100
        let cutoff = Int(ceil(minimum * 254))
        var candidates = [Int]()
        for raw in frame.indices {
            let i = Int(raw)
            guard Int(frame.grid[i]) >= cutoff,
                  abs(Double(i % 7000) + 0.5 - cx) <= width * 0.55 + 1,
                  abs(Double(i / 7000) + 0.5 - cy) <= height * 0.55 + 1 else { continue }
            candidates.append(i)
        }
        if candidates.count > 2400 {
            simplified = true
            let scale = max(1, Int(ceil(max(width, height) / 40)))
            var peaks = [Int:Int]()
            for i in candidates {
                let key = (i / 7000 / scale) * 7000 + (i % 7000 / scale)
                if let previous = peaks[key], frame.grid[previous] >= frame.grid[i] { continue }
                peaks[key] = i
            }
            candidates = peaks.values.sorted()
        }
        func band(_ i: Int) -> Int {
            Self.levels.lastIndex { $0 * 254 <= Double(frame.grid[i]) } ?? 0
        }
        var output = [HailPatch]()
        var cursor = 0
        while cursor < candidates.count {
            let start = candidates[cursor], level = band(start)
            var end = start
            cursor += 1
            while cursor < candidates.count, candidates[cursor] == end + 1,
                  end % 7000 < 6999, band(end + 1) == level {
                end += 1
                cursor += 1
            }
            let north = 55 - Double(start / 7000) / 100
            let west = -130 + Double(start % 7000) / 100
            let east = west + Double(end - start + 1) / 100
            output.append(HailPatch(id: start, band: level, corners: [
                .init(latitude: north, longitude: west), .init(latitude: north, longitude: east),
                .init(latitude: north - 0.01, longitude: east), .init(latitude: north - 0.01, longitude: west)
            ]))
        }
        patches = output
    }
}
