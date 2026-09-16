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
///     categories: ["experimental"],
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

    /// The categories this feature belongs to. Empty by default.
    ///
    /// A category is a label a ``FeatureAudience`` can rule on: hide it, fix it, or leave
    /// it to the user. Tagging a feature is how it inherits that ruling — so deciding
    /// what a plan, a role or a build gets is done once per category rather than once
    /// per feature, and stays done when the next feature arrives.
    ///
    /// A set, not one label, because the two useful questions rarely partition the same
    /// way: a feature can be both `experimental` and `photos`. Where an audience rules
    /// differently on two of a feature's categories, the most restrictive wins — see
    /// ``FeatureAudience/access(for:)-8jzqm``.
    ///
    /// Compile-time metadata like everything else here: categories are never persisted,
    /// so retagging a feature in a new version simply retags it.
    public let categories: Set<String>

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
    ///   - categories: Labels an audience can rule on. Empty — the default — leaves the
    ///     feature outside every category ruling. See ``categories``.
    ///   - systemImage: Optional SF Symbol for the management UI.
    ///   - defaultValue: Value used when nothing has been stored.
    public init(
        name: String,
        description: String,
        implementationDate: Date,
        dependency: String? = nil,
        categories: Set<String> = [],
        systemImage: String? = nil,
        defaultValue: Bool
    ) {
        self.name = name
        self.description = description
        self.implementationDate = implementationDate
        self.dependency = dependency
        self.categories = categories
        self.systemImage = systemImage
        self.defaultValue = defaultValue
        self.isEnabled = defaultValue
    }

    /// The same, with the categories named by a ``FeatureCategoryKey`` enum instead of
    /// by string — so a typo is a build error rather than a feature nobody can see.
    ///
    /// - Parameters:
    ///   - categories: The feature's categories, as key cases.
    ///   - Everything else: as ``init(name:description:implementationDate:dependency:categories:systemImage:defaultValue:)``.
    public init<Category: FeatureCategoryKey>(
        name: String,
        description: String,
        implementationDate: Date,
        dependency: String? = nil,
        categories: Set<Category>,
        systemImage: String? = nil,
        defaultValue: Bool
    ) {
        self.init(name: name,
                  description: description,
                  implementationDate: implementationDate,
                  dependency: dependency,
                  categories: Set(categories.map(\.rawValue)),
                  systemImage: systemImage,
                  defaultValue: defaultValue)
    }

    /// Whether this feature carries a given category.
    /// - Parameter category: A category name.
    public func isIn(_ category: String) -> Bool { categories.contains(category) }

    /// Type-safe variant of ``isIn(_:)-4h1bp``.
    /// - Parameter category: A ``FeatureCategoryKey`` case.
    public func isIn<Category: FeatureCategoryKey>(_ category: Category) -> Bool {
        categories.contains(category.rawValue)
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case name, description, implementationDate, dependency, categories
        case systemImage, defaultValue, isEnabled
    }

    /// Decodes a feature, tolerating data written before a key existed.
    ///
    /// Hand-written for one reason: the synthesised decoder would demand a `categories`
    /// key, and a catalogue encoded before categories existed has none. Absent means
    /// "no categories", which is exactly what it meant at the time. `isEnabled` falls
    /// back to `defaultValue` for the same reason.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        description = try container.decode(String.self, forKey: .description)
        implementationDate = try container.decode(Date.self, forKey: .implementationDate)
        dependency = try container.decodeIfPresent(String.self, forKey: .dependency)
        categories = try container.decodeIfPresent(Set<String>.self, forKey: .categories) ?? []
        systemImage = try container.decodeIfPresent(String.self, forKey: .systemImage)
        let declaredDefault = try container.decode(Bool.self, forKey: .defaultValue)
        defaultValue = declaredDefault
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? declaredDefault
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
