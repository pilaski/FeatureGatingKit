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

## Categories and audiences

A feature can optionally carry a set of **categories**, and a gate carries one
**audience** saying what each category is worth to the person in front of the app.
That is the whole mechanism: decide once per category what a plan, a role or a build
gets, and every feature added afterwards inherits the decision by being tagged.

```swift
enum AppCategory: String, FeatureCategoryKey, CaseIterable {
    case core
    case experimental
    case professional
}

Feature(
    name: "agentMode",
    description: "Enable agentic requests and the agent mode button.",
    implementationDate: Feature.date("2025-05-01"),
    categories: [AppCategory.experimental],
    systemImage: "cpu.fill",
    defaultValue: false
)
```

Three things a category can be worth:

| `FeatureAccess` | In the management UI | `isEnabled` |
|---|---|---|
| `.hidden` | not listed | always `false` |
| `.readOnly` | listed, switch fixed | as stored / defaulted |
| `.adjustable` | listed, switch moves | as stored / defaulted |

```swift
// Staff build: everyone else never sees the experimental flags.
gate.audience = FeatureAudience([AppCategory.experimental: .hidden])

// Subscriber: the professional features are on and not theirs to switch off.
gate.audience = FeatureAudience([AppCategory.professional: .readOnly])

// Two shorthands for the common shapes.
gate.audience = .only([AppCategory.core.rawValue])          // and nothing else
gate.audience = .hiding([AppCategory.experimental.rawValue]) // everything but these
```

Then ask the gate what it may show:

```swift
gate.visibleFeatures                       // what a settings screen should list
gate.access(AppFeature.agentMode)          // .hidden / .readOnly / .adjustable
gate.categories                            // every category in the catalogue, sorted
gate.features(inCategory: AppCategory.core)

FeatureManagementView(gate: gate, groupsByCategory: true)   // a section per category
```

**Worth knowing.**

- **Opt-in.** A feature with no categories, and a gate with no audience, behave exactly
  as they did before any of this existed — `unlistedAccess` defaults to `.adjustable`.
- **The most restrictive category wins.** A feature tagged both `experimental` and
  `photos`, shown to an audience that hides `experimental`, is hidden. A second label is
  not a way around a withheld one, and a category nobody ruled on cannot widen another.
- **Hiding takes the capability, not just the switch.** A hidden feature reports
  `false` from `isEnabled` whatever is stored, and anything depending on it is off too.
  `isFeatureEnabled` throws `.withheld(name:)`, which is distinct from `.disabled(name:)`
  on purpose: switched off is a choice someone made, withheld is not on offer.
- **`setFeature` obeys the audience.** A write to a `.readOnly` or `.hidden` feature is
  ignored, the same way a write to an unknown name is — so the rule is enforced by the
  gate rather than only honoured by the UI.
- **Reset leaves what the user never controlled.** `resetToDefaults()` restores only the
  features this audience may adjust.
- **The audience is not persisted.** Who is asking is the host's to establish on every
  launch, from a licence, a sign-in or a build configuration. Only the enabled/disabled
  map is stored.
- **What a `.readOnly` feature is fixed *at*** is whatever is stored for it, falling back
  to its `defaultValue` — so the declared default is how you decide what a locked
  category is worth. A value the user themselves stored before the category was locked
  stays.
- **Validate the names.** `FeatureGate.validateCategories(_:against:)` reports catalogue
  categories with no matching enum case, the way `validateCatalog(_:against:)` does for
  feature names. A mistyped category is not an error anywhere — it is simply a label no
  audience ever rules on.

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
