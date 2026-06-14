import Foundation

/// Saved location the user can re-teleport to with one click.
///
/// macOS 13 backport: was a SwiftData `@Model` on Apple Silicon; here
/// it's a plain `Codable` class persisted via `Store<Bookmark>` (JSON
/// file in Application Support). See `ModelStoreShim.swift` for the
/// rest of the substitution.
final class Bookmark: PersistentModel {
    static var storeFileName: String { "bookmarks.json" }

    let id: UUID
    /// User-visible name, e.g. "Home", "台北 101", "Office 上班路線終點".
    var name: String
    var lat: Double
    var lng: Double
    /// Free-form category. Sidebar groups bookmarks by category and
    /// shows them as collapsible sections; an empty string means
    /// "uncategorised" (the sidebar puts those at the top).
    var category: String
    /// SF Symbol name. Defaults to a generic pin so a bookmark
    /// added with no chosen icon still renders cleanly.
    var iconSymbol: String
    /// When the user added this bookmark. Used for sort order
    /// (newest first within a category) and lets us show a "added
    /// today / yesterday / N days ago" label later if needed.
    var createdAt: Date
    /// User-defined sort position. Only meaningful when
    /// BookmarksSection is in `.manual` sort mode; ignored otherwise.
    var sortOrder: Int = 0
    /// Optional remote image URL. When set, the bookmark row shows a
    /// camera button that opens a sheet rendering the image inline via
    /// `AsyncImage`. Nothing is downloaded eagerly — the system
    /// URLCache handles caching for the session. `nil` (the default
    /// for migrated rows) hides the button entirely.
    var imageURL: String? = nil

    init(
        name: String,
        lat: Double,
        lng: Double,
        category: String = "",
        iconSymbol: String = "mappin.circle.fill",
        imageURL: String? = nil,
        createdAt: Date = .now
    ) {
        self.id = UUID()
        self.name = name
        self.lat = lat
        self.lng = lng
        self.category = category
        self.iconSymbol = iconSymbol
        self.imageURL = imageURL
        self.createdAt = createdAt
    }

    // MARK: Codable

    enum CodingKeys: String, CodingKey {
        case id, name, lat, lng, category, iconSymbol, createdAt, sortOrder, imageURL
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        self.name = try c.decode(String.self, forKey: .name)
        self.lat = try c.decode(Double.self, forKey: .lat)
        self.lng = try c.decode(Double.self, forKey: .lng)
        self.category = (try? c.decode(String.self, forKey: .category)) ?? ""
        self.iconSymbol = (try? c.decode(String.self, forKey: .iconSymbol)) ?? "mappin.circle.fill"
        self.createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? .now
        self.sortOrder = (try? c.decode(Int.self, forKey: .sortOrder)) ?? 0
        self.imageURL = try? c.decode(String.self, forKey: .imageURL)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(lat, forKey: .lat)
        try c.encode(lng, forKey: .lng)
        try c.encode(category, forKey: .category)
        try c.encode(iconSymbol, forKey: .iconSymbol)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(sortOrder, forKey: .sortOrder)
        try c.encodeIfPresent(imageURL, forKey: .imageURL)
    }
}
