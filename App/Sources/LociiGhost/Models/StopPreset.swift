import Foundation

/// User-saved list of multi-stop coordinates — like a "favourite" for
/// the Multi-Stop panel. v1.11.0 addition.
///
/// macOS 13 backport: was a SwiftData `@Model`; here it's a plain
/// `Codable` class persisted via `Store<StopPreset>`. Same shape as
/// `Route` minus the per-row icon.
final class StopPreset: PersistentModel {
    static var storeFileName: String { "stop_presets.json" }

    let id: UUID

    /// User-visible name. Required at save time.
    var name: String

    /// JSON-encoded `[Coordinate]`. Keeps the encoded form on disk so
    /// schema migrations stay cheap.
    var coordinatesJSON: String

    /// Cached point count so list rows don't have to decode the whole
    /// blob just to render "12 stops".
    var stopCount: Int

    var createdAt: Date

    init(
        name: String,
        coordinates: [Coordinate],
        createdAt: Date = .now,
    ) {
        self.id = UUID()
        self.name = name
        self.createdAt = createdAt
        let encoded = (try? JSONEncoder().encode(coordinates)) ?? Data()
        self.coordinatesJSON = String(data: encoded, encoding: .utf8) ?? "[]"
        self.stopCount = coordinates.count
    }

    /// Decode the persisted JSON back into a usable list.
    var coordinates: [Coordinate] {
        get {
            guard let data = coordinatesJSON.data(using: .utf8) else { return [] }
            return (try? JSONDecoder().decode([Coordinate].self, from: data)) ?? []
        }
        set {
            let encoded = (try? JSONEncoder().encode(newValue)) ?? Data()
            coordinatesJSON = String(data: encoded, encoding: .utf8) ?? "[]"
            stopCount = newValue.count
        }
    }

    // MARK: Codable

    enum CodingKeys: String, CodingKey {
        case id, name, coordinatesJSON, stopCount, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        self.name = try c.decode(String.self, forKey: .name)
        self.coordinatesJSON = (try? c.decode(String.self, forKey: .coordinatesJSON)) ?? "[]"
        self.stopCount = (try? c.decode(Int.self, forKey: .stopCount)) ?? 0
        self.createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? .now
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(coordinatesJSON, forKey: .coordinatesJSON)
        try c.encode(stopCount, forKey: .stopCount)
        try c.encode(createdAt, forKey: .createdAt)
    }
}
