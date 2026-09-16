import Foundation

/// A compile-time-checked name for a feature category.
///
/// Categories are the answer to "which of these features does *this* user get?".
/// A feature declares the categories it belongs to; a ``FeatureAudience`` says what
/// each category is worth to the person in front of the app. Deciding that once per
/// category beats deciding it once per feature, and it keeps deciding it when the
/// next feature is added.
///
/// Like ``FeatureKey``, this exists so call sites can stop spelling strings:
///
/// ```swift
/// enum AppCategory: String, FeatureCategoryKey, CaseIterable {
///     case core
///     case experimental
///     case professional
/// }
///
/// let audience = FeatureAudience([AppCategory.experimental: .hidden])
/// ```
///
/// - Important: The `rawValue` must match the strings used in ``Feature/categories``.
///   Use ``FeatureGate/validateCategories(_:against:)`` in a test to prove they agree.
public protocol FeatureCategoryKey: RawRepresentable, Hashable, Sendable where RawValue == String {}
