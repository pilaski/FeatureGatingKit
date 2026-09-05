import Foundation

/// Persistence backend for feature state.
///
/// Only the enabled/disabled map is persisted — never the feature declarations themselves,
/// which always come from the host's catalogue. That means adding a feature picks up its
/// `defaultValue`, and removing one silently orphans whatever was stored under its name.
///
/// Implement this to move feature state somewhere other than `UserDefaults` — a Keychain,
/// iCloud key-value store, or a remote configuration service.
public protocol FeatureStorage: Sendable {

    /// Reads the persisted enabled/disabled map. Returns an empty dictionary when nothing is stored.
    func load() -> [String: Bool]

    /// Replaces the persisted map.
    /// - Parameter states: Feature name to enabled-state mapping.
    func save(_ states: [String: Bool])

    /// Removes all persisted state, so the next ``load()`` returns an empty dictionary.
    func clear()
}

// MARK: - UserDefaults

/// Default ``FeatureStorage`` backed by `UserDefaults`, storing the map as JSON under a single key.
public struct UserDefaultsFeatureStorage: FeatureStorage, @unchecked Sendable {

    /// The `UserDefaults` key the JSON map is written to.
    public let key: String

    private let defaults: UserDefaults

    /// Creates a `UserDefaults`-backed store.
    ///
    /// - Parameters:
    ///   - key: Key to store the JSON map under. Give each app its own key when several
    ///     share a suite, otherwise their catalogues will overwrite one another.
    ///   - defaults: The `UserDefaults` instance to use. Defaults to `.standard`.
    public init(key: String = "feature_flags", defaults: UserDefaults = .standard) {
        self.key = key
        self.defaults = defaults
    }

    public func load() -> [String: Bool] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: Bool].self, from: data) else {
            return [:]
        }
        return decoded
    }

    public func save(_ states: [String: Bool]) {
        guard let encoded = try? JSONEncoder().encode(states) else { return }
        defaults.set(encoded, forKey: key)
    }

    public func clear() {
        defaults.removeObject(forKey: key)
    }
}

// MARK: - In-memory

/// Non-persisting ``FeatureStorage`` for tests and SwiftUI previews.
public final class InMemoryFeatureStorage: FeatureStorage, @unchecked Sendable {

    private let lock = NSLock()
    private var states: [String: Bool]

    /// Creates an in-memory store.
    /// - Parameter states: Initial state map. Defaults to empty.
    public init(states: [String: Bool] = [:]) {
        self.states = states
    }

    public func load() -> [String: Bool] {
        lock.lock()
        defer { lock.unlock() }
        return states
    }

    public func save(_ states: [String: Bool]) {
        lock.lock()
        defer { lock.unlock() }
        self.states = states
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        states = [:]
    }
}
