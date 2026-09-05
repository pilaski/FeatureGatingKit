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
/// dependent feature's toggle is disabled while its parent is off.
///
/// - Important: Must be placed inside a `Form` or `List`. It has no container of its own.
public struct FeatureManagementView: View {

    @ObservedObject private var gate: FeatureGate

    private let featuresHeader: String
    private let dependentHeader: String
    private let dependentFooter: String
    private let resetTitle: String
    private let showsResetButton: Bool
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
    ///   - fallbackSystemImage: SF Symbol used for features that declare no `systemImage`.
    public init(
        gate: FeatureGate,
        featuresHeader: String = "Features",
        dependentHeader: String = "Dependent Features",
        dependentFooter: String = "These features require their parent feature to be enabled first.",
        resetTitle: String = "Reset All Features to Defaults",
        showsResetButton: Bool = true,
        fallbackSystemImage: String = "togglepower"
    ) {
        self._gate = ObservedObject(wrappedValue: gate)
        self.featuresHeader = featuresHeader
        self.dependentHeader = dependentHeader
        self.dependentFooter = dependentFooter
        self.resetTitle = resetTitle
        self.showsResetButton = showsResetButton
        self.fallbackSystemImage = fallbackSystemImage
    }

    public var body: some View {
        let independent = gate.features.filter { $0.dependency == nil }
        let dependent = gate.features.filter { $0.dependency != nil }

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
                    let parentEnabled = feature.dependency.map { gate.isEnabled($0) } ?? true
                    row(for: feature, parentEnabled: parentEnabled)
                        .disabled(!parentEnabled)
                }
            } header: {
                Text(dependentHeader)
            } footer: {
                Text(dependentFooter)
            }
        }

        if showsResetButton {
            Section {
                Button(resetTitle, role: .destructive) {
                    gate.resetToDefaults()
                }
            }
        }
    }

    @ViewBuilder
    private func row(for feature: Feature, parentEnabled: Bool) -> some View {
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
    }
}
