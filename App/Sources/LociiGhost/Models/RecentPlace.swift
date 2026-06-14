import Foundation

/// One entry in the "Recent Places" capsule shown on the map.
///
/// macOS 13 backport: was a SwiftData `@Model`; here a plain `Codable`
/// class persisted via `Store<RecentPlace>`. AppState's
/// `recordRecentPlace(...)` keeps the same 50-row cap and dedup rules
/// — the persistence backend is the only thing that changed.
final class RecentPlace: PersistentModel {
    static var storeFileName: String { "recent_places.json" }

    let id: UUID

    /// Display name. For search results this is the user's query
    /// (or the resolved place name when geocoding succeeded). For
    /// raw coord taps it's the lat/lng formatted to 5dp.
    var label: String
    var lat: Double
    var lng: Double
    /// What the user did to create this entry. Drives the icon and
    /// the "back" action. Stored as the raw string so we don't have
    /// to teach the persistence layer about the enum.
    var kindRaw: String
    /// When this happened.
    var createdAt: Date

    init(
        label: String,
        lat: Double,
        lng: Double,
        kind: Kind,
        createdAt: Date = .now
    ) {
        self.id = UUID()
        self.label = label
        self.lat = lat
        self.lng = lng
        self.kindRaw = kind.rawValue
        self.createdAt = createdAt
    }

    var kind: Kind {
        Kind(rawValue: kindRaw) ?? .teleport
    }

    enum Kind: String, CaseIterable, Codable {
        case teleport
        case navigate
        case search
        case coord

        var symbol: String {
            switch self {
            case .teleport: return "scope"
            case .navigate: return "arrow.triangle.turn.up.right.circle"
            case .search:   return "magnifyingglass"
            case .coord:    return "circle.grid.cross"
            }
        }
    }

    // MARK: Codable

    enum CodingKeys: String, CodingKey {
        case id, label, lat, lng, kindRaw, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        self.label = try c.decode(String.self, forKey: .label)
        self.lat = try c.decode(Double.self, forKey: .lat)
        self.lng = try c.decode(Double.self, forKey: .lng)
        self.kindRaw = (try? c.decode(String.self, forKey: .kindRaw)) ?? Kind.teleport.rawValue
        self.createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? .now
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(label, forKey: .label)
        try c.encode(lat, forKey: .lat)
        try c.encode(lng, forKey: .lng)
        try c.encode(kindRaw, forKey: .kindRaw)
        try c.encode(createdAt, forKey: .createdAt)
    }
}
