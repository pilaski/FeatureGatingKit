import Combine
import Foundation

/// Runtime registry for a host application's feature flags.
///
/// The gate owns a catalogue of ``Feature`` declarations supplied by the host and layers
/// persisted enabled/disabled state on top of it. Declarations are compile-time data;
/// only the state map is written to ``FeatureStorage``.
///
/// ```swift
/// let gate = FeatureGate(features: AppFeature.catalog)
///
/// if gate.isEnabled(AppFeature.agentMode) {
///     // …
/// }
/// ```
///
/// - Important: This type is `@MainActor`-isolated and publishes changes, so it can be used
///   directly as an `@EnvironmentObject` or `@StateObject`.
@MainActor
public final class FeatureGate: ObservableObject {

    /// The current catalogue, with persisted state applied. Ordered as the host declared it.
    @Published public private(set) var features: [Feature]

    /// The declarations this gate was created with, before any stored state was applied.
    private let catalog: [Feature]

    /// Name-keyed view of ``features`` for O(1) lookup.
    private var index: [String: Feature]

    private let storage: FeatureStorage

    // MARK: - Init

    /// Creates a gate over a catalogue of features.
    ///
    /// Persisted state is loaded immediately: any feature with a stored value takes that
    /// value, and any feature without one takes its `defaultValue`.
    ///
    /// - Parameters:
    ///   - features: The host's feature declarations.
    ///   - storage: Where enabled-state is persisted. Defaults to `UserDefaults` under
    ///     the key `"feature_flags"`.
    public init(features: [Feature], storage: FeatureStorage = UserDefaultsFeatureStorage()) {
        self.catalog = features
        self.storage = storage
        let resolved = Self.apply(states: storage.load(), to: features)
        self.features = resolved
        self.index = Dictionary(uniqueKeysWithValues: resolved.map { ($0.name, $0) })
    }

    // MARK: - Querying

    /// Returns whether a feature and its entire dependency chain are enabled.
    ///
    /// - Parameter name: The feature's name.
    /// - Returns: `true` when the feature and every ancestor it depends on are enabled.
    /// - Throws: ``FeatureError/doesNotExist(name:)`` when `name` — or a name in its
    ///   dependency chain — is not registered; ``FeatureError/disabled(name:)`` when the
    ///   feature or an ancestor is switched off; ``FeatureError/circularDependency(name:)``
    ///   when the chain loops back on itself.
    public func isFeatureEnabled(_ name: String) throws -> Bool {
        var visited: Set<String> = []
        var current = name

        while true {
            guard visited.insert(current).inserted else {
                throw FeatureError.circularDependency(name: name)
            }
            guard let feature = index[current] else {
                throw FeatureError.doesNotExist(name: current)
            }
            guard feature.isEnabled else {
                throw FeatureError.disabled(name: current)
            }
            guard let dependency = feature.dependency else {
                return true
            }
            current = dependency
        }
    }

    /// Non-throwing convenience wrapper around ``isFeatureEnabled(_:)``.
    ///
    /// - Parameter name: The feature's name.
    /// - Returns: `true` only when the feature and its whole dependency chain are enabled;
    ///   `false` for a disabled, unknown or circular feature.
    public func isEnabled(_ name: String) -> Bool {
        (try? isFeatureEnabled(name)) == true
    }

    /// Type-safe variant of ``isEnabled(_:)-9lqfm``.
    ///
    /// - Parameter key: A ``FeatureKey`` whose `rawValue` is the feature's name.
    /// - Returns: `true` only when the feature and its whole dependency chain are enabled.
    public func isEnabled<Key: FeatureKey>(_ key: Key) -> Bool {
        isEnabled(key.rawValue)
    }

    /// Type-safe variant of ``isFeatureEnabled(_:)``.
    ///
    /// - Parameter key: A ``FeatureKey`` whose `rawValue` is the feature's name.
    /// - Returns: `true` when the feature and every ancestor it depends on are enabled.
    /// - Throws: The same errors as ``isFeatureEnabled(_:)``.
    public func isFeatureEnabled<Key: FeatureKey>(_ key: Key) throws -> Bool {
        try isFeatureEnabled(key.rawValue)
    }

    /// Looks up a single declaration.
    /// - Parameter name: The feature's name.
    /// - Returns: The feature, or `nil` when no feature is registered under that name.
    public func feature(named name: String) -> Feature? {
        index[name]
    }

    // MARK: - Mutation

    /// Sets a feature's enabled state and persists the change.
    ///
    /// Unknown names are ignored.
    ///
    /// - Parameters:
    ///   - name: The feature's name.
    ///   - enabled: The new state.
    public func setFeature(_ name: String, enabled: Bool) {
        guard let position = features.firstIndex(where: { $0.name == name }) else { return }
        guard features[position].isEnabled != enabled else { return }
        features[position].isEnabled = enabled
        index[name] = features[position]
        persist()
    }

    /// Type-safe variant of ``setFeature(_:enabled:)-3qk8p``.
    /// - Parameters:
    ///   - key: A ``FeatureKey`` whose `rawValue` is the feature's name.
    ///   - enabled: The new state.
    public func setFeature<Key: FeatureKey>(_ key: Key, enabled: Bool) {
        setFeature(key.rawValue, enabled: enabled)
    }

    /// Flips a feature's enabled state and persists the change. Unknown names are ignored.
    /// - Parameter name: The feature's name.
    public func toggleFeature(_ name: String) {
        guard let feature = index[name] else { return }
        setFeature(name, enabled: !feature.isEnabled)
    }

    /// Type-safe variant of ``toggleFeature(_:)-2y5nr``.
    /// - Parameter key: A ``FeatureKey`` whose `rawValue` is the feature's name.
    public func toggleFeature<Key: FeatureKey>(_ key: Key) {
        toggleFeature(key.rawValue)
    }

    /// Restores every feature to its declared `defaultValue` and clears persisted state.
    public func resetToDefaults() {
        features = catalog
        index = Dictionary(uniqueKeysWithValues: catalog.map { ($0.name, $0) })
        storage.clear()
    }

    // MARK: - Validation

    /// Checks that a catalogue and a ``FeatureKey`` enum describe the same set of features.
    ///
    /// Intended for a unit test, so a renamed feature or a forgotten enum case fails the
    /// build rather than silently returning `false` at runtime. Also reports declarations
    /// whose `dependency` names a feature that is not in the catalogue.
    ///
    /// - Parameters:
    ///   - catalog: The feature declarations to check.
    ///   - keyType: The `CaseIterable` key enum to check against.
    /// - Returns: Human-readable problem descriptions. Empty means the two agree.
    public static func validateCatalog<Key>(
        _ catalog: [Feature],
        against keyType: Key.Type
    ) -> [String] where Key: FeatureKey & CaseIterable {
        var problems: [String] = []

        let catalogNames = Set(catalog.map(\.name))
        let keyNames = Set(Key.allCases.map(\.rawValue))

        for missing in keyNames.subtracting(catalogNames).sorted() {
            problems.append("Key \"\(missing)\" has no matching Feature in the catalog")
        }
        for extra in catalogNames.subtracting(keyNames).sorted() {
            problems.append("Feature \"\(extra)\" has no matching key case")
        }
        if catalogNames.count != catalog.count {
            problems.append("Catalog contains duplicate feature names")
        }
        for feature in catalog {
            if let dependency = feature.dependency, !catalogNames.contains(dependency) {
                problems.append("Feature \"\(feature.name)\" depends on unknown \"\(dependency)\"")
            }
        }
        return problems
    }

    // MARK: - Private

    private func persist() {
        storage.save(Dictionary(uniqueKeysWithValues: features.map { ($0.name, $0.isEnabled) }))
    }

    private static func apply(states: [String: Bool], to features: [Feature]) -> [Feature] {
        guard !states.isEmpty else { return features }
        return features.map { feature in
            guard let stored = states[feature.name] else { return feature }
            var copy = feature
            copy.isEnabled = stored
            return copy
        }
    }
}
