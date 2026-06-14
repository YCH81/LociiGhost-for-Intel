import Foundation

/// Single-instance preferences record.
///
/// macOS 13 backport: was a SwiftData `@Model`; now a plain `Codable`
/// class persisted via `Store<AppPreferences>` (single-element file).
/// `fetchOrCreate(_:)` still returns the one row, creating it when the
/// store is empty.
final class AppPreferences: PersistentModel {
    static var storeFileName: String { "preferences.json" }

    let id: UUID

    // ── Map camera ──────────────────────────────────────────────
    var mapCenterLat: Double?
    var mapCenterLng: Double?
    var mapSpanMeters: Double?

    // ── Speed / profile ─────────────────────────────────────────
    var travelProfileRaw: String

    var customSpeedMps: Double?

    // ── Last simulated position ─────────────────────────────────
    var lastSimulatedLat: Double?
    var lastSimulatedLng: Double?

    // ── v1.9: Route-complete alert sound ────────────────────────
    var alertSoundEnabled: Bool = false

    // ── v1.9: Google Geocoding fallback ─────────────────────────
    var googleGeocodeAPIKey: String?

    // ── v1.9.1: Routing engine picker ───────────────────────────
    var routingEngineRaw: String = "mapkit"

    // ── v1.9.4: Appearance mode ─────────────────────────────────
    var appearanceModeRaw: String = "system"

    init(
        travelProfileRaw: String = "driving"
    ) {
        self.id = UUID()
        self.travelProfileRaw = travelProfileRaw
    }

    /// Return the singleton row, creating it when the store is empty.
    /// macOS 13 backport: takes a `ModelContext` shim instead of a real
    /// SwiftData ModelContext. `@MainActor` because the shim's stores
    /// live on the main actor (ObservableObject sources for SwiftUI).
    @MainActor
    static func fetchOrCreate(_ ctx: ModelContext) -> AppPreferences {
        let descriptor = FetchDescriptor<AppPreferences>()
        if let existing = (try? ctx.fetch(descriptor))?.first {
            return existing
        }
        let fresh = AppPreferences()
        ctx.insert(fresh)
        try? ctx.save()
        return fresh
    }

    // MARK: Codable

    enum CodingKeys: String, CodingKey {
        case id, mapCenterLat, mapCenterLng, mapSpanMeters, travelProfileRaw
        case customSpeedMps, lastSimulatedLat, lastSimulatedLng
        case alertSoundEnabled, googleGeocodeAPIKey, routingEngineRaw, appearanceModeRaw
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        self.mapCenterLat = try? c.decode(Double.self, forKey: .mapCenterLat)
        self.mapCenterLng = try? c.decode(Double.self, forKey: .mapCenterLng)
        self.mapSpanMeters = try? c.decode(Double.self, forKey: .mapSpanMeters)
        self.travelProfileRaw = (try? c.decode(String.self, forKey: .travelProfileRaw)) ?? "driving"
        self.customSpeedMps = try? c.decode(Double.self, forKey: .customSpeedMps)
        self.lastSimulatedLat = try? c.decode(Double.self, forKey: .lastSimulatedLat)
        self.lastSimulatedLng = try? c.decode(Double.self, forKey: .lastSimulatedLng)
        self.alertSoundEnabled = (try? c.decode(Bool.self, forKey: .alertSoundEnabled)) ?? false
        self.googleGeocodeAPIKey = try? c.decode(String.self, forKey: .googleGeocodeAPIKey)
        self.routingEngineRaw = (try? c.decode(String.self, forKey: .routingEngineRaw)) ?? "mapkit"
        self.appearanceModeRaw = (try? c.decode(String.self, forKey: .appearanceModeRaw)) ?? "system"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(mapCenterLat, forKey: .mapCenterLat)
        try c.encodeIfPresent(mapCenterLng, forKey: .mapCenterLng)
        try c.encodeIfPresent(mapSpanMeters, forKey: .mapSpanMeters)
        try c.encode(travelProfileRaw, forKey: .travelProfileRaw)
        try c.encodeIfPresent(customSpeedMps, forKey: .customSpeedMps)
        try c.encodeIfPresent(lastSimulatedLat, forKey: .lastSimulatedLat)
        try c.encodeIfPresent(lastSimulatedLng, forKey: .lastSimulatedLng)
        try c.encode(alertSoundEnabled, forKey: .alertSoundEnabled)
        try c.encodeIfPresent(googleGeocodeAPIKey, forKey: .googleGeocodeAPIKey)
        try c.encode(routingEngineRaw, forKey: .routingEngineRaw)
        try c.encode(appearanceModeRaw, forKey: .appearanceModeRaw)
    }
}
