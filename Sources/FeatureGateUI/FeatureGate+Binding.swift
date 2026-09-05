import FeatureGate
import SwiftUI

extension FeatureGate {

    /// A two-way binding to a feature's enabled state, for use with `Toggle`.
    ///
    /// Reading the binding reports the feature's own switch only — it deliberately does
    /// **not** fold in the dependency chain, so a management UI can show a child's stored
    /// state while its parent is off. Use ``FeatureGate/isEnabled(_:)-9lqfm`` to decide
    /// whether a capability is actually available.
    ///
    /// - Parameter name: The feature's name.
    /// - Returns: A binding that reads and writes that feature's stored state. Unknown names
    ///   read as `false` and ignore writes.
    ///
    /// - Note: Captures the gate strongly. The gate is expected to outlive any view holding
    ///   the binding, which is the case when it is a `@StateObject` on the app.
    public func binding(for name: String) -> Binding<Bool> {
        Binding(
            get: { self.feature(named: name)?.isEnabled ?? false },
            set: { newValue in self.setFeature(name, enabled: newValue) }
        )
    }

    /// Type-safe variant of ``binding(for:)-1mcdu``.
    /// - Parameter key: A ``FeatureKey`` whose `rawValue` is the feature's name.
    /// - Returns: A binding that reads and writes that feature's stored state.
    public func binding<Key: FeatureKey>(for key: Key) -> Binding<Bool> {
        binding(for: key.rawValue)
    }
}
