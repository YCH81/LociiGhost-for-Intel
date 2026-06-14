import Foundation
import Combine

// MARK: - macOS 13 backport of the SwiftData API surface AppState uses
//
// The Apple Silicon repo persists Bookmark / Route / StopPreset /
// RecentPlace / AppPreferences via SwiftData's `@Model` + `ModelContext`.
// SwiftData ships from macOS 14, so this Intel build replaces it with a
// pair of pieces that together preserve every call site shape in
// AppState (modelContext.insert / .delete / .save / .fetch / .fetchCount):
//
//   1. Each former `@Model class` becomes a plain `final class X: Codable`
//      with an injected UUID `id`. The class layout — properties,
//      initialisers, computed accessors — stays unchanged so the rest
//      of the codebase reads identically.
//
//   2. `ModelContext` is a class living here that fans every call out
//      to a per-type `Store<T>` instance. Each Store keeps an in-memory
//      `items: [T]` array and writes the whole array to a JSON file in
//      `~/Library/Application Support/LociiGhost/` on every mutation
//      (or batched via `save()`). Views observe the Store, not the
//      Context, so SwiftUI invalidation paths land on the right
//      changes.
//
// Whatever's not in AppState's API menu is not implemented — this is a
// SHIM, not a full SwiftData replacement.

/// Marker protocol every persisted model conforms to. Mirrors
/// SwiftData's PersistentModel just enough that generic fetch
/// signatures keep type-checking.
protocol PersistentModel: AnyObject, Codable, Identifiable where ID == UUID {
    static var storeFileName: String { get }
}

/// macOS-13 stand-in for `SwiftData.FetchDescriptor`. The AppState code
/// reads:
///   * `sortBy` — a `(T, T) -> Bool` `areInIncreasingOrder` closure
///     (same signature as `Array.sorted(by:)`). We sidestep
///     Foundation's `SortDescriptor` entirely because its
///     `init(_:order:)` keypath constructor needs macOS 14, and
///     composing multi-key sorts portably is messier than just
///     letting the caller hand us a closure.
///   * `predicate` — closure-based filter applied in-memory. Replaces
///     the SwiftData `#Predicate<T> { ... }` macro at call sites.
///   * `fetchLimit` — capped post-sort / post-filter.
struct FetchDescriptor<T: PersistentModel> {
    var sortBy: ((T, T) -> Bool)?
    var predicate: ((T) -> Bool)?
    var fetchLimit: Int?

    init() {
        self.sortBy = nil
        self.predicate = nil
        self.fetchLimit = nil
    }

    init(sortBy: @escaping (T, T) -> Bool) {
        self.sortBy = sortBy
        self.predicate = nil
        self.fetchLimit = nil
    }

    /// Predicate-accepting overload — call sites that used
    /// `#Predicate<T> { … }` on Apple Silicon get to use the same
    /// `(T) -> Bool` shape here (the macOS-13 backport rewrites each
    /// site to pass a plain closure).
    init(predicate: @escaping (T) -> Bool,
         sortBy: ((T, T) -> Bool)? = nil) {
        self.sortBy = sortBy
        self.predicate = predicate
        self.fetchLimit = nil
    }
}

/// Per-type in-memory + on-disk holder. ObservableObject so views can
/// observe `items` directly; AppState reaches into `items` via the
/// `ModelContext` shim instead.
@MainActor
final class Store<T: PersistentModel>: ObservableObject {
    @Published private(set) var items: [T] = []
    private let fileURL: URL

    init() {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first!
            .appendingPathComponent("LociiGhost", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: support,
            withIntermediateDirectories: true,
        )
        self.fileURL = support.appendingPathComponent(T.storeFileName)
        self.items = Self.loadFromDisk(fileURL: self.fileURL)
    }

    private static func loadFromDisk(fileURL: URL) -> [T] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([T].self, from: data)) ?? []
    }

    /// Replace the entire in-memory array. Used by `ModelContext`'s
    /// bulk-import / bulk-delete paths.
    func setItems(_ next: [T]) {
        self.items = next
        flush()
    }

    func insert(_ item: T) {
        items.append(item)
        flush()
    }

    func delete(_ item: T) {
        items.removeAll { $0.id == item.id }
        flush()
    }

    /// Write `items` to disk atomically. Cheap for our scales (a few
    /// hundred bookmarks or routes, ≪ 1 MB).
    func flush() {
        do {
            let data = try JSONEncoder().encode(items)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Don't crash the app over a write hiccup — next mutation
            // will retry.
        }
    }
}

/// SwiftData's ModelContext is a transaction-aware reference; here it's
/// just a registry of per-type Stores. The vast majority of AppState's
/// calls go through `insert` / `delete` / `save` / `fetch`, all of which
/// we forward to the matching Store. ObservableObject so views that
/// inject the context can re-render when sub-stores change (we re-publish
/// inner objectWillChange via Combine).
@MainActor
final class ModelContext: ObservableObject {
    let bookmarks: Store<Bookmark>
    let routes: Store<Route>
    let stopPresets: Store<StopPreset>
    let recentPlaces: Store<RecentPlace>
    let preferences: Store<AppPreferences>

    /// Combined `objectWillChange` so a consumer can listen to the
    /// context as one unit. Forwards every inner store's
    /// `objectWillChange`.
    private var cancellables: Set<AnyCancellable> = []

    init() {
        self.bookmarks = Store<Bookmark>()
        self.routes = Store<Route>()
        self.stopPresets = Store<StopPreset>()
        self.recentPlaces = Store<RecentPlace>()
        self.preferences = Store<AppPreferences>()

        for publisher in [
            bookmarks.objectWillChange,
            routes.objectWillChange,
            stopPresets.objectWillChange,
            recentPlaces.objectWillChange,
            preferences.objectWillChange,
        ] {
            publisher
                .sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &cancellables)
        }
    }

    // MARK: - SwiftData-shaped API ----------------------------------

    /// Insert a model into its matching Store. Type-erased dispatch
    /// because AppState calls `modelContext.insert(...)` against the
    /// abstract model object; we sniff the runtime type to route.
    func insert<T: PersistentModel>(_ object: T) {
        switch object {
        case let b as Bookmark:     bookmarks.insert(b)
        case let r as Route:        routes.insert(r)
        case let s as StopPreset:   stopPresets.insert(s)
        case let rp as RecentPlace: recentPlaces.insert(rp)
        case let p as AppPreferences: preferences.insert(p)
        default: break
        }
    }

    func delete<T: PersistentModel>(_ object: T) {
        switch object {
        case let b as Bookmark:     bookmarks.delete(b)
        case let r as Route:        routes.delete(r)
        case let s as StopPreset:   stopPresets.delete(s)
        case let rp as RecentPlace: recentPlaces.delete(rp)
        case let p as AppPreferences: preferences.delete(p)
        default: break
        }
    }

    /// No-op — every Store auto-persists on mutation. SwiftData's
    /// implicit-transaction model means call sites pepper `save()`
    /// liberally; in our world they're already saved.
    func save() throws {
        // Intentionally empty — Store.flush ran inline already.
    }

    func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> [T] {
        var raw = itemsForType(T.self)
        if let pred = descriptor.predicate {
            raw = raw.filter(pred)
        }
        if let cmp = descriptor.sortBy {
            raw.sort(by: cmp)
        }
        if let limit = descriptor.fetchLimit {
            raw = Array(raw.prefix(limit))
        }
        return raw
    }

    func fetchCount<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> Int {
        var raw = itemsForType(T.self)
        if let pred = descriptor.predicate {
            raw = raw.filter(pred)
        }
        return raw.count
    }

    private func itemsForType<T: PersistentModel>(_ type: T.Type) -> [T] {
        switch type {
        case is Bookmark.Type:        return bookmarks.items as! [T]
        case is Route.Type:           return routes.items as! [T]
        case is StopPreset.Type:      return stopPresets.items as! [T]
        case is RecentPlace.Type:     return recentPlaces.items as! [T]
        case is AppPreferences.Type:  return preferences.items as! [T]
        default: return []
        }
    }
}

// Multi-key sort is handled inline by `ModelContext.fetch` via stable
// right-to-left descriptor application — no extension needed.
