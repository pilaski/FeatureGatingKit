import Foundation

/// What one category is worth to the person in front of the app.
///
/// The three answers a settings screen can give about a switch: it isn't there, it
/// is there but fixed, or it is theirs to move.
public enum FeatureAccess: String, Codable, CaseIterable, Comparable, Sendable {

    /// Not on offer and not in force.
    ///
    /// The feature is left out of the management UI **and** reports disabled from
    /// ``FeatureGate/isEnabled(_:)-9lqfm`` whatever is stored against it, so hiding a
    /// category takes the capability away rather than only the switch. A feature that
    /// depends on a hidden one is off too.
    case hidden

    /// In force, on offer, and not theirs to change.
    ///
    /// Shown in the management UI with the switch fixed at whatever is stored — or, for
    /// someone who has never touched it, at the declared `defaultValue`. Setting the
    /// default is therefore how a host decides what a locked category is fixed *at*;
    /// a value the user themselves stored before the category was locked stays.
    case readOnly

    /// Theirs to switch on and off.
    ///
    /// What every feature had before categories existed, what a feature with no
    /// categories still has, and the default for a category nobody has ruled on.
    case adjustable

    /// Ordered from least to most: `hidden` < `readOnly` < `adjustable`.
    ///
    /// So that a feature in several categories can take the **least** of them —
    /// see ``FeatureAudience/access(for:)-8jzqm``.
    public static func < (lhs: FeatureAccess, rhs: FeatureAccess) -> Bool {
        lhs.rank < rhs.rank
    }

    private var rank: Int {
        switch self {
        case .hidden: return 0
        case .readOnly: return 1
        case .adjustable: return 2
        }
    }
}

/// What a user — or a group of users — is allowed to do with each category.
///
/// A gate holds one of these (``FeatureGate/audience``) and consults it before showing
/// a switch, before letting one move, and before reporting a feature as enabled. It is
/// the piece that makes categories worth declaring: the host decides once per category
/// what a plan, a role or a build gets, and every feature added afterwards inherits that
/// decision by being tagged.
///
/// ```swift
/// // Everyone sees the ordinary features; the experimental ones are for staff.
/// gate.audience = FeatureAudience([AppCategory.experimental: .hidden])
///
/// // A subscriber sees the professional ones but cannot switch them off.
/// gate.audience = FeatureAudience([AppCategory.professional: .readOnly])
/// ```
///
/// Nothing here is persisted. An audience describes who is asking, which is the host's
/// to work out — from a licence, a login, a build configuration — and to hand over on
/// every launch. Only the enabled/disabled map is stored, exactly as before.
public struct FeatureAudience: Codable, Equatable, Sendable {

    /// Access for the categories named here.
    public var categoryAccess: [String: FeatureAccess]

    /// Access for a category nobody has ruled on, and for a feature that declares no
    /// categories at all.
    ///
    /// `.adjustable` by default, which is what makes this whole mechanism opt-in: a
    /// host that declares no categories and sets no audience gets the behaviour it had
    /// before any of this existed.
    public var unlistedAccess: FeatureAccess

    /// Creates an audience from category names.
    /// - Parameters:
    ///   - categoryAccess: Access per category name.
    ///   - unlistedAccess: Access for everything else. Defaults to `.adjustable`.
    public init(categoryAccess: [String: FeatureAccess] = [:],
                unlistedAccess: FeatureAccess = .adjustable) {
        self.categoryAccess = categoryAccess
        self.unlistedAccess = unlistedAccess
    }

    /// Creates an audience from a ``FeatureCategoryKey`` enum, so the category names
    /// are checked by the compiler rather than spelled twice.
    /// - Parameters:
    ///   - categoryAccess: Access per category.
    ///   - unlistedAccess: Access for everything else. Defaults to `.adjustable`.
    public init<Category: FeatureCategoryKey>(_ categoryAccess: [Category: FeatureAccess],
                                              unlistedAccess: FeatureAccess = .adjustable) {
        self.init(
            categoryAccess: Dictionary(uniqueKeysWithValues:
                categoryAccess.map { ($0.key.rawValue, $0.value) }),
            unlistedAccess: unlistedAccess)
    }

    /// Everything, to everyone. What a gate has until it is given something else, and
    /// what every host had before categories existed.
    public static let unrestricted = FeatureAudience()

    /// These categories and nothing else: anything not named is hidden.
    ///
    /// The shape of "this plan includes exactly these".
    ///
    /// - Parameters:
    ///   - categories: The categories on offer.
    ///   - access: What they are worth. Defaults to `.adjustable`.
    /// - Returns: An audience granting `access` to `categories` and hiding the rest —
    ///   **including** features that declare no categories, which are named by no
    ///   category and so fall to the hidden default.
    public static func only(_ categories: Set<String>,
                            access: FeatureAccess = .adjustable) -> FeatureAudience {
        let granted = Dictionary(uniqueKeysWithValues: categories.map { ($0, access) })
        return FeatureAudience(categoryAccess: granted, unlistedAccess: .hidden)
    }

    /// Everything except these, which are hidden. The shape of "not for this build".
    /// - Parameter categories: The categories to withhold.
    public static func hiding(_ categories: Set<String>) -> FeatureAudience {
        // `FeatureAccess.hidden` spelled out rather than `.hidden`: inside a tuple
        // inside a `map` inside a `Dictionary` initialiser there is no contextual type
        // left to infer it from without unpicking the whole expression first.
        let withheld = Dictionary(uniqueKeysWithValues:
            categories.map { ($0, FeatureAccess.hidden) })
        return FeatureAudience(categoryAccess: withheld, unlistedAccess: .adjustable)
    }

    /// What one category is worth here.
    /// - Parameter category: A category name.
    /// - Returns: Its stated access, or ``unlistedAccess`` when nobody has ruled on it.
    public func access(for category: String) -> FeatureAccess {
        categoryAccess[category] ?? unlistedAccess
    }

    /// What a feature's whole set of categories is worth here.
    ///
    /// **The least of them.** A feature tagged both `experimental` and `photos`, shown
    /// to an audience that hides `experimental`, is hidden: a category withheld is
    /// withheld, and a second label on the same feature is not a way around it. It also
    /// fails the safe way — a category somebody forgot to rule on cannot quietly widen
    /// what another one granted.
    ///
    /// - Parameter categories: The feature's categories. Empty falls to ``unlistedAccess``.
    /// - Returns: The most restrictive access among them.
    public func access(for categories: Set<String>) -> FeatureAccess {
        guard !categories.isEmpty else { return unlistedAccess }
        return categories.map { access(for: $0) }.min() ?? unlistedAccess
    }
}
