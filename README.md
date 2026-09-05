# FeatureGate

A small, dependency-free feature-flag store for SwiftUI apps.

Declare your flags as data, query them with compile-time-checked keys, persist them
wherever you like, and drop in a ready-made management UI.

- **`FeatureGate`** — Foundation + Combine only. The model, the store, the persistence protocol.
- **`FeatureGateUI`** — SwiftUI `Binding` helpers and `FeatureManagementView`.

## Install

```swift
.package(url: "https://github.com/<owner>/FeatureGate", from: "1.0.0")
```

Or add it as a local package (`File ▸ Add Package Dependencies… ▸ Add Local…`).

## Use

**1. Declare the catalogue and a key enum.** The enum's `rawValue` must match each
`Feature.name`; `FeatureGate.validateCatalog(_:against:)` proves it in a test.

```swift
import FeatureGate

enum AppFeature: String, FeatureKey, CaseIterable {
    case agentMode
    case gitVersionControl
    case shellTool

    static let catalog: [Feature] = [
        Feature(
            name: "agentMode",
            description: "Enable agentic requests and the agent mode button.",
            implementationDate: Feature.date("2025-05-01"),
            systemImage: "cpu.fill",
            defaultValue: false
        ),
        Feature(
            name: "gitVersionControl",
            description: "Branch per session, staging and committing from the app.",
            implementationDate: Feature.date("2025-05-01"),
            systemImage: "arrow.triangle.branch",
            defaultValue: false
        ),
        Feature(
            name: "shellTool",
            description: "Offer the shell tool to the model.",
            implementationDate: Feature.date("2025-05-01"),
            dependency: "agentMode",
            systemImage: "terminal.fill",
            defaultValue: true
        ),
    ]
}
```

**2. Create the gate once and inject it.**

```swift
@main
struct MyApp: App {
    @StateObject private var featureGate = FeatureGate(features: AppFeature.catalog)

    var body: some Scene {
        WindowGroup {
            ContentView().environmentObject(featureGate)
        }
    }
}
```

**3. Query it.**

```swift
@EnvironmentObject var featureGate: FeatureGate

if featureGate.isEnabled(AppFeature.agentMode) {
    AgentModeButton()
}
```

**4. Manage it.** `FeatureManagementView` renders `Section`s, so put it in your own `Form`:

```swift
Form {
    Section("Debug") { /* your settings */ }
    FeatureManagementView(gate: featureGate)
}
```

## Behaviour worth knowing

**Declarations are code, state is data.** Only the `[name: Bool]` map is persisted.
Adding a feature picks up its `defaultValue`; removing one orphans its stored value
harmlessly; renaming one resets it, because the name *is* the storage key.

**Dependencies resolve transitively.** `isEnabled` walks the whole chain, so disabling a
grandparent disables everything beneath it. Cycles throw `FeatureError.circularDependency`
instead of hanging.

**`isEnabled` vs `binding(for:)`.** `isEnabled` folds in the dependency chain and answers
"is this capability available?". `binding(for:)` reads a feature's own switch only, so a
management UI can show a child's stored state while its parent is off.

**Errors are usually collapsed.** `isEnabled` returns `false` for disabled, unknown and
circular alike. Reach for `isFeatureEnabled(_:)` when you need to tell an intentional
switch-off from a typo — the thrown error names the specific feature that failed.

## Custom storage

`UserDefaults` is the default. Conform to `FeatureStorage` to put state anywhere else —
Keychain, iCloud key-value store, a remote config service:

```swift
public protocol FeatureStorage: Sendable {
    func load() -> [String: Bool]
    func save(_ states: [String: Bool])
    func clear()
}
```

`InMemoryFeatureStorage` ships for tests and previews. Give each app its own key when
several share a `UserDefaults` suite:

```swift
FeatureGate(
    features: AppFeature.catalog,
    storage: UserDefaultsFeatureStorage(key: "myapp_feature_flags")
)
```

## Requirements

iOS 16+ / macOS 13+, Swift 5.9+. No external dependencies.
