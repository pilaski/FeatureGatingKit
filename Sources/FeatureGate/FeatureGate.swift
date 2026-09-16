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

    /// What the current user — or group of users — may do with each category.
    ///
    /// Consulted before a switch is shown, before one is allowed to move, and before a
    /// feature is reported as enabled. Assigning a new one republishes, so a management
    /// UI follows a licence or a login changing underneath it.
    ///
    /// Not persisted: who is asking is the host's to establish on every launch, from a
    /// licence, a sign-in or a build configuration. Only the enabled/disabled map is
    /// stored, exactly as before. See ``FeatureAudience``.
    @Published public var audience: FeatureAudience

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
    ///   - audience: What this user may see and change, per category. Defaults to
    ///     ``FeatureAudience/unrestricted``, which is the behaviour of a gate with no
    ///     categories at all.
    public init(features: [Feature],
                storage: FeatureStorage = UserDefaultsFeatureStorage(),
                audience: FeatureAudience = .unrestricted) {
        self.catalog = features
        self.storage = storage
        self.audience = audience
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
    ///   dependency chain — is not registered; ``FeatureError/withheld(name:)`` when the
    ///   feature or an ancestor is in a category this ``audience`` does not get;
    ///   ``FeatureError/disabled(name:)`` when the feature or an ancestor is switched
    ///   off; ``FeatureError/circularDependency(name:)`` when the chain loops back on
    ///   itself.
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
            // Before the switch, not after: a category this audience does not get is a
            // stronger statement than a switch that happens to be off, and it is the
            // one worth reporting. Inside the loop, so a feature whose *parent* is
            // withheld is withheld too — the chain is only as available as its weakest
            // link, exactly as it is only as enabled as its weakest link.
            guard audience.access(for: feature.categories) != .hidden else {
                throw FeatureError.withheld(name: current)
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

    // MARK: - Categories

    /// What this audience may do with one feature.
    ///
    /// Category rulings only. It deliberately says nothing about the dependency chain:
    /// a child of a switched-off parent is still `.adjustable` — it is the user's to
    /// move, it just will not do anything until the parent is on, which is what the
    /// management UI already explains in the row. Use ``isEnabled(_:)-9lqfm`` for
    /// "is this capability actually available".
    ///
    /// - Parameter name: The feature's name.
    /// - Returns: The access its categories resolve to; `.hidden` for an unknown name.
    public func access(_ name: String) -> FeatureAccess {
        guard let feature = index[name] else { return .hidden }
        return audience.access(for: feature.categories)
    }

    /// Type-safe variant of ``access(_:)-1tqvz``.
    /// - Parameter key: A ``FeatureKey`` whose `rawValue` is the feature's name.
    public func access<Key: FeatureKey>(_ key: Key) -> FeatureAccess {
        access(key.rawValue)
    }

    /// Every feature this audience may see, in catalogue order.
    ///
    /// What a management UI should list. The hidden ones are not merely switched off —
    /// they are not on offer, and a row explaining why would be a row about something
    /// the reader cannot have.
    public var visibleFeatures: [Feature] {
        self.features.filter { audience.access(for: $0.categories) != .hidden }
    }

    /// Every category named anywhere in the catalogue, sorted.
    ///
    /// Sorted rather than in declaration order because a `Set` has none — a feature's
    /// categories are unordered by construction, so any order across features would be
    /// half arbitrary anyway. Alphabetical at least never changes when a feature moves.
    public var categories: [String] {
        Array(Set(self.features.flatMap(\.categories))).sorted()
    }

    /// The features carrying a category, in catalogue order.
    /// - Parameter category: A category name.
    public func features(inCategory category: String) -> [Feature] {
        // `self.` because the property and this method share a base name, and a
        // bare `features` here is one more thing for the type checker to rule on.
        self.features.filter { $0.categories.contains(category) }
    }

    /// Type-safe variant of ``features(inCategory:)-6n3ys``.
    /// - Parameter category: A ``FeatureCategoryKey`` case.
    public func features<Category: FeatureCategoryKey>(inCategory category: Category) -> [Feature] {
        features(inCategory: category.rawValue)
    }

    // MARK: - Mutation

    /// Sets a feature's enabled state and persists the change.
    ///
    /// Unknown names are ignored, and so are features this audience may not adjust —
    /// which is what makes ``FeatureAccess/readOnly`` and ``FeatureAccess/hidden``
    /// enforceable rather than a suggestion the UI happens to honour. Ignored rather
    /// than trapped or thrown: a refused write is the answer to "may I", and every
    /// caller here already treats an unknown name the same way.
    ///
    /// - Parameters:
    ///   - name: The feature's name.
    ///   - enabled: The new state.
    public func setFeature(_ name: String, enabled: Bool) {
        guard access(name) == .adjustable else { return }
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

    /// Restores every feature this audience may adjust to its declared `defaultValue`.
    ///
    /// Only those: a reset is the user undoing their own choices, and a feature they
    /// were never allowed to move is not one of them. With the default unrestricted
    /// audience that is every feature, and the stored map is cleared outright as it
    /// always was.
    public func resetToDefaults() {
        let untouchable = self.features.filter { audience.access(for: $0.categories) != .adjustable }
        guard !untouchable.isEmpty else {
            features = catalog
            index = Dictionary(uniqueKeysWithValues: catalog.map { ($0.name, $0) })
            storage.clear()
            return
        }
        let keep = Dictionary(uniqueKeysWithValues: untouchable.map { ($0.name, $0.isEnabled) })
        features = catalog.map { declared in
            guard let held = keep[declared.name] else { return declared }
            var copy = declared
            copy.isEnabled = held
            return copy
        }
        index = Dictionary(uniqueKeysWithValues: features.map { ($0.name, $0) })
        persist()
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

    /// Checks that every category a catalogue names has a case in a
    /// ``FeatureCategoryKey`` enum.
    ///
    /// The companion to ``validateCatalog(_:against:)``, for the same reason: a
    /// mistyped category is not an error anywhere — it is simply a label no audience
    /// ever rules on, so the feature quietly keeps the unlisted access and nobody finds
    /// out until someone asks why the experimental flag is on in production.
    ///
    /// Only that direction. A case with no features yet is a category waiting for its
    /// first one, which is how a catalogue grows and not something to fail a test over.
    ///
    /// - Parameters:
    ///   - catalog: The feature declarations to check.
    ///   - categoryType: The `CaseIterable` category enum to check against.
    /// - Returns: Human-readable problem descriptions. Empty means every category is known.
    public static func validateCategories<Category>(
        _ catalog: [Feature],
        against categoryType: Category.Type
    ) -> [String] where Category: FeatureCategoryKey & CaseIterable {
        let known = Set(Category.allCases.map(\.rawValue))
        var problems: [String] = []
        for feature in catalog.sorted(by: { $0.name < $1.name }) {
            for unknown in feature.categories.subtracting(known).sorted() {
                problems.append("Feature \"\(feature.name)\" is in unknown category \"\(unknown)\"")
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
