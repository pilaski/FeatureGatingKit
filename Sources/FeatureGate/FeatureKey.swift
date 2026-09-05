import Foundation

/// A compile-time-checked key for a feature.
///
/// `FeatureGate` stores features by `String`, because a feature catalogue is application
/// data rather than library code. Conforming an enum to `FeatureKey` gives call sites
/// compile-time safety without making the gate itself generic:
///
/// ```swift
/// enum AppFeature: String, FeatureKey, CaseIterable {
///     case agentMode
///     case gitVersionControl
/// }
///
/// if gate.isEnabled(AppFeature.agentMode) { … }   // typo-proof
/// ```
///
/// - Important: The `rawValue` must match the `name` of the corresponding ``Feature``.
///   Use ``FeatureGate/validateCatalog(against:)`` in a test to prove the two stay in sync.
public protocol FeatureKey: RawRepresentable, Hashable, Sendable where RawValue == String {}
