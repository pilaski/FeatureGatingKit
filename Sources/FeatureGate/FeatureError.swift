import Foundation

/// Errors thrown when resolving a feature.
///
/// Most call sites use the non-throwing ``FeatureGate/isEnabled(_:)-4vt1z`` wrapper, which
/// collapses every case below to `false`. Use ``FeatureGate/isFeatureEnabled(_:)`` when you
/// need to distinguish "switched off" from "this flag does not exist" — the latter is almost
/// always a typo or a stale feature name.
public enum FeatureError: Error, LocalizedError, Equatable, Sendable {

    /// The feature, or one of the features it depends on, is switched off.
    case disabled(name: String)

    /// No feature is registered under this name.
    case doesNotExist(name: String)

    /// The dependency chain starting at this feature contains a cycle.
    case circularDependency(name: String)

    /// The current licence or entitlement does not permit this feature.
    ///
    /// - Note: Reserved. `FeatureGate` never throws this itself; it exists so hosts that
    ///   layer an entitlement check on top of the gate can report through the same error type.
    case licenseInvalid(name: String)

    public var errorDescription: String? {
        switch self {
        case .disabled(let name):
            return "Feature \"\(name)\" is disabled"
        case .doesNotExist(let name):
            return "Feature \"\(name)\" does not exist"
        case .circularDependency(let name):
            return "Feature \"\(name)\" has a circular dependency chain"
        case .licenseInvalid(let name):
            return "License does not permit feature \"\(name)\""
        }
    }
}
