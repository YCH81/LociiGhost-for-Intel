import Foundation

/// User-saved multi-point route — typically the result of a GPX import.
///
/// macOS 13 backport: was a SwiftData `@Model` on Apple Silicon; here
/// it's a plain `Codable` class persisted via `Store<Route>`. The
/// JSON-encoded coordinates blob (`pointsJSON`) is now just a string
/// field in the encoded Route record; we still expose a typed `points`
/// accessor that hides encode/decode.
final class Route: PersistentModel {
    static var storeFileName: String { "routes.json" }

    let id: UUID

    /// User-visible name. Pre-filled from the GPX filename on import,
    /// editable via the same sheet pattern bookmarks use.
    var name: String

    /// Optional grouping label, mirrors `Bookmark.category`. Empty
    /// string means uncategorised; the sidebar lifts those to the top.
    var category: String

    /// SF Symbol name shown in the sidebar row.
    var iconSymbol: String

    /// JSON-encoded `[Coordinate]`. We keep the encoded form on disk so
    /// migration stays cheap; the Swift API exposes a typed `points`
    /// getter / setter that hides the encode/decode.
    var pointsJSON: String

    /// Cached point count so list rows don't have to decode the whole
    /// blob just to render "(274 pts)". Kept in sync by the points
    /// setter.
    var pointCount: Int

    var createdAt: Date

    init(
        name: String,
        points: [Coordinate],
        category: String = "",
        iconSymbol: String = "point.bottomleft.forward.to.point.topright.scurvepath.fill",
        createdAt: Date = .now
    ) {
        self.id = UUID()
        self.name = name
        self.category = category
        self.iconSymbol = iconSymbol
        self.createdAt = createdAt
        let encoded = (try? JSONEncoder().encode(points)) ?? Data()
        self.pointsJSON = String(data: encoded, encoding: .utf8) ?? "[]"
        self.pointCount = points.count
    }

    /// Decode the persisted JSON back into a usable list. Returns an
    /// empty array if the blob is corrupt.
    var points: [Coordinate] {
        get {
            guard let data = pointsJSON.data(using: .utf8) else { return [] }
            return (try? JSONDecoder().decode([Coordinate].self, from: data)) ?? []
        }
        set {
            let encoded = (try? JSONEncoder().encode(newValue)) ?? Data()
            pointsJSON = String(data: encoded, encoding: .utf8) ?? "[]"
            pointCount = newValue.count
        }
    }

    // MARK: Codable

    enum CodingKeys: String, CodingKey {
        case id, name, category, iconSymbol, pointsJSON, pointCount, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        self.name = try c.decode(String.self, forKey: .name)
        self.category = (try? c.decode(String.self, forKey: .category)) ?? ""
        self.iconSymbol = (try? c.decode(String.self, forKey: .iconSymbol))
            ?? "point.bottomleft.forward.to.point.topright.scurvepath.fill"
        self.pointsJSON = (try? c.decode(String.self, forKey: .pointsJSON)) ?? "[]"
        self.pointCount = (try? c.decode(Int.self, forKey: .pointCount)) ?? 0
        self.createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? .now
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(category, forKey: .category)
        try c.encode(iconSymbol, forKey: .iconSymbol)
        try c.encode(pointsJSON, forKey: .pointsJSON)
        try c.encode(pointCount, forKey: .pointCount)
        try c.encode(createdAt, forKey: .createdAt)
    }
}
