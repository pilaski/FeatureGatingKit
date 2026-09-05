import Foundation

/// A single gated capability.
///
/// A `Feature` is a declaration: it describes what the flag is, when it was introduced,
/// what it depends on and how it behaves when nothing has been stored yet. Only
/// ``isEnabled`` is persisted — every other property is compile-time metadata supplied
/// by the host application.
///
/// ```swift
/// Feature(
///     name: "agentMode",
///     description: "Enable agentic requests and the agent mode button.",
///     implementationDate: Feature.date("2025-05-01"),
///     systemImage: "cpu.fill",
///     defaultValue: false
/// )
/// ```
public struct Feature: Identifiable, Codable, Equatable, Hashable, Sendable {

    /// Unique string key used to look up the feature.
    ///
    /// This is the value persisted in storage, so renaming a feature orphans any
    /// state stored under the old name.
    public let name: String

    /// Human-readable description shown in the management UI.
    public let description: String

    /// When this feature was first introduced.
    public let implementationDate: Date

    /// Name of another `Feature` that must also be enabled for this one to count as enabled.
    ///
    /// Dependency chains are resolved transitively by ``FeatureGate/isFeatureEnabled(_:)``.
    public let dependency: String?

    /// SF Symbol name used by the management UI. Falls back to a generic icon when `nil`.
    public let systemImage: String?

    /// The value used when no stored preference exists.
    public let defaultValue: Bool

    /// Current enabled/disabled state. This is the only property that is persisted.
    public var isEnabled: Bool

    public var id: String { name }

    /// Creates a feature declaration.
    ///
    /// - Parameters:
    ///   - name: Unique string key. Also the persistence key.
    ///   - description: Human-readable description for the management UI.
    ///   - implementationDate: When the feature was introduced.
    ///   - dependency: Optional parent feature that must also be enabled.
    ///   - systemImage: Optional SF Symbol for the management UI.
    ///   - defaultValue: Value used when nothing has been stored.
    public init(
        name: String,
        description: String,
        implementationDate: Date,
        dependency: String? = nil,
        systemImage: String? = nil,
        defaultValue: Bool
    ) {
        self.name = name
        self.description = description
        self.implementationDate = implementationDate
        self.dependency = dependency
        self.systemImage = systemImage
        self.defaultValue = defaultValue
        self.isEnabled = defaultValue
    }
}

// MARK: - Convenience

extension Feature {

    /// Parses a `yyyy-MM-dd` string in UTC.
    ///
    /// Provided so hosts can declare feature catalogues without reimplementing a formatter.
    /// Returns the current date if `dateString` cannot be parsed.
    ///
    /// - Parameter dateString: A date in `yyyy-MM-dd` form, e.g. `"2025-05-01"`.
    /// - Returns: The parsed date, or `Date()` when parsing fails.
    public static func date(_ dateString: String) -> Date {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.date(from: dateString) ?? Date()
    }
}
