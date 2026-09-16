import FeatureGate
import SwiftUI

/// Ready-made management UI for a ``FeatureGate``.
///
/// Renders `Section`s rather than its own container, so it drops into an existing
/// `Form` or `List` alongside the host's other settings:
///
/// ```swift
/// Form {
///     Section("Debug Settings") { … }
///     FeatureManagementView(gate: featureGate)
/// }
/// ```
///
/// Features are split into independent ones and those declaring a `dependency`; a
/// dependent feature's toggle is disabled while its parent is off. Pass
/// `groupsByCategory: true` to section them by ``Feature/categories`` instead.
///
/// The gate's ``FeatureGate/audience`` decides what appears at all and what can be
/// moved: a feature in a hidden category is left out, and one in a read-only category
/// is shown with its switch fixed.
///
/// - Important: Must be placed inside a `Form` or `List`. It has no container of its own.
public struct FeatureManagementView: View {

    @ObservedObject private var gate: FeatureGate

    private let featuresHeader: String
    private let dependentHeader: String
    private let dependentFooter: String
    private let resetTitle: String
    private let showsResetButton: Bool
    private let groupsByCategory: Bool
    private let uncategorizedHeader: String
    private let fallbackSystemImage: String

    /// Creates the management UI.
    ///
    /// - Parameters:
    ///   - gate: The gate to display and mutate.
    ///   - featuresHeader: Header for the independent-features section.
    ///   - dependentHeader: Header for the dependent-features section.
    ///   - dependentFooter: Footer explaining the dependency rule.
    ///   - resetTitle: Title of the reset button.
    ///   - showsResetButton: Whether to render the destructive reset button.
    ///   - groupsByCategory: Section the features by category rather than by whether
    ///     they have a dependency. Off by default, so an existing host's screen is
    ///     unchanged.
    ///   - uncategorizedHeader: Header for the features that declare no category, when
    ///     grouping. Only drawn when there are some.
    ///   - fallbackSystemImage: SF Symbol used for features that declare no `systemImage`.
    public init(
        gate: FeatureGate,
        featuresHeader: String = "Features",
        dependentHeader: String = "Dependent Features",
        dependentFooter: String = "These features require their parent feature to be enabled first.",
        resetTitle: String = "Reset All Features to Defaults",
        showsResetButton: Bool = true,
        groupsByCategory: Bool = false,
        uncategorizedHeader: String = "Other",
        fallbackSystemImage: String = "togglepower"
    ) {
        self._gate = ObservedObject(wrappedValue: gate)
        self.featuresHeader = featuresHeader
        self.dependentHeader = dependentHeader
        self.dependentFooter = dependentFooter
        self.resetTitle = resetTitle
        self.showsResetButton = showsResetButton
        self.groupsByCategory = groupsByCategory
        self.uncategorizedHeader = uncategorizedHeader
        self.fallbackSystemImage = fallbackSystemImage
    }

    public var body: some View {
        // Only what this audience is on offer. A hidden feature is not switched off —
        // it is not a thing the reader has — so there is nothing to explain in a row.
        let visible = gate.visibleFeatures

        if groupsByCategory {
            categorySections(visible)
        } else {
            dependencySections(visible)
        }

        // Nothing to reset when nothing on the screen can be moved.
        if showsResetButton && visible.contains(where: { gate.access($0.name) == .adjustable }) {
            Section {
                Button(resetTitle, role: .destructive) {
                    gate.resetToDefaults()
                }
            }
        }
    }

    // MARK: - Layouts

    /// The original layout: independent features, then the ones with a parent.
    @ViewBuilder
    private func dependencySections(_ visible: [Feature]) -> some View {
        let independent = visible.filter { $0.dependency == nil }
        let dependent = visible.filter { $0.dependency != nil }

        Section {
            ForEach(independent) { feature in
                row(for: feature, parentEnabled: true)
            }
        } header: {
            Text(featuresHeader)
        }

        if !dependent.isEmpty {
            Section {
                ForEach(dependent) { feature in
                    row(for: feature, parentEnabled: parentEnabled(feature))
                }
            } header: {
                Text(dependentHeader)
            } footer: {
                Text(dependentFooter)
            }
        }
    }

    /// One section per category, then one for the features that carry none.
    ///
    /// A feature in several categories is listed under the first of them alphabetically
    /// rather than in each. Repeating a row would be honest about the tagging and wrong
    /// about the screen: a settings list has to name every switch exactly once, or the
    /// reader is left working out whether two rows are two things.
    @ViewBuilder
    private func categorySections(_ visible: [Feature]) -> some View {
        let uncategorized = visible.filter { $0.categories.isEmpty }

        ForEach(gate.categories, id: \.self) { category in
            let members = visible.filter { $0.categories.sorted().first == category }
            if !members.isEmpty {
                Section {
                    ForEach(members) { feature in
                        row(for: feature, parentEnabled: parentEnabled(feature))
                    }
                } header: {
                    Text(category)
                }
            }
        }

        if !uncategorized.isEmpty {
            Section {
                ForEach(uncategorized) { feature in
                    row(for: feature, parentEnabled: parentEnabled(feature))
                }
            } header: {
                Text(gate.categories.isEmpty ? featuresHeader : uncategorizedHeader)
            }
        }
    }

    // MARK: - Rows

    private func parentEnabled(_ feature: Feature) -> Bool {
        feature.dependency.map { gate.isEnabled($0) } ?? true
    }

    @ViewBuilder
    private func row(for feature: Feature, parentEnabled: Bool) -> some View {
        let adjustable = gate.access(feature.name) == .adjustable
        Toggle(isOn: gate.binding(for: feature.name)) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(feature.name)
                    if let dependency = feature.dependency, !parentEnabled {
                        Text("Requires \"\(dependency)\" to be enabled")
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else {
                        Text(feature.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: feature.systemImage ?? fallbackSystemImage)
            }
        }
        // Two reasons a switch will not move, and they read the same to the finger:
        // the parent is off, or this audience does not get to decide. The first is
        // explained in the row above; the second needs no explaining, because a switch
        // somebody else set is not a question being put to the reader.
        .disabled(!parentEnabled || !adjustable)
    }
}
