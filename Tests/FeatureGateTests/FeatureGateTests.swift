import XCTest
@testable import FeatureGate

@MainActor
final class FeatureGateTests: XCTestCase {

    // MARK: - Fixtures

    private enum TestKey: String, FeatureKey, CaseIterable {
        case root
        case child
        case grandchild
        case standalone
    }

    private func makeCatalog() -> [Feature] {
        [
            Feature(name: "root", description: "Root", implementationDate: Feature.date("2025-01-01"), defaultValue: true),
            Feature(name: "child", description: "Child", implementationDate: Feature.date("2025-01-01"), dependency: "root", defaultValue: true),
            Feature(name: "grandchild", description: "Grandchild", implementationDate: Feature.date("2025-01-01"), dependency: "child", defaultValue: true),
            Feature(name: "standalone", description: "Standalone", implementationDate: Feature.date("2025-01-01"), defaultValue: false),
        ]
    }

    private func makeGate(storage: FeatureStorage = InMemoryFeatureStorage()) -> FeatureGate {
        FeatureGate(features: makeCatalog(), storage: storage)
    }

    // MARK: - Defaults

    func testUsesDefaultValueWhenNothingStored() {
        let gate = makeGate()
        XCTAssertTrue(gate.isEnabled("root"))
        XCTAssertFalse(gate.isEnabled("standalone"))
    }

    func testStoredStateOverridesDefault() {
        let storage = InMemoryFeatureStorage(states: ["standalone": true, "root": false])
        let gate = makeGate(storage: storage)
        XCTAssertTrue(gate.isEnabled("standalone"))
        XCTAssertFalse(gate.isEnabled("root"))
    }

    func testUnknownStoredNamesAreIgnored() {
        let storage = InMemoryFeatureStorage(states: ["removedLongAgo": true])
        let gate = makeGate(storage: storage)
        XCTAssertEqual(gate.features.count, 4)
        XCTAssertNil(gate.feature(named: "removedLongAgo"))
    }

    // MARK: - Dependencies

    func testDependencyChainIsResolvedTransitively() {
        let gate = makeGate()
        XCTAssertTrue(gate.isEnabled("grandchild"))

        // Disabling the root must disable the whole chain, not just the direct child.
        gate.setFeature("root", enabled: false)
        XCTAssertFalse(gate.isEnabled("child"))
        XCTAssertFalse(gate.isEnabled("grandchild"))
    }

    func testDisabledAncestorIsReportedByName() {
        let gate = makeGate()
        gate.setFeature("root", enabled: false)
        XCTAssertThrowsError(try gate.isFeatureEnabled("grandchild")) { error in
            XCTAssertEqual(error as? FeatureError, .disabled(name: "root"))
        }
    }

    func testCircularDependencyThrowsRatherThanHanging() {
        let cyclic = [
            Feature(name: "a", description: "A", implementationDate: Date(), dependency: "b", defaultValue: true),
            Feature(name: "b", description: "B", implementationDate: Date(), dependency: "a", defaultValue: true),
        ]
        let gate = FeatureGate(features: cyclic, storage: InMemoryFeatureStorage())
        XCTAssertThrowsError(try gate.isFeatureEnabled("a")) { error in
            XCTAssertEqual(error as? FeatureError, .circularDependency(name: "a"))
        }
        XCTAssertFalse(gate.isEnabled("a"))
    }

    func testUnknownFeatureThrows() {
        let gate = makeGate()
        XCTAssertThrowsError(try gate.isFeatureEnabled("nope")) { error in
            XCTAssertEqual(error as? FeatureError, .doesNotExist(name: "nope"))
        }
        XCTAssertFalse(gate.isEnabled("nope"))
    }

    // MARK: - Mutation & persistence

    func testSetFeaturePersists() {
        let storage = InMemoryFeatureStorage()
        let gate = makeGate(storage: storage)
        gate.setFeature("standalone", enabled: true)

        let reloaded = FeatureGate(features: makeCatalog(), storage: storage)
        XCTAssertTrue(reloaded.isEnabled("standalone"))
    }

    func testToggleFlipsState() {
        let gate = makeGate()
        XCTAssertFalse(gate.isEnabled("standalone"))
        gate.toggleFeature("standalone")
        XCTAssertTrue(gate.isEnabled("standalone"))
    }

    func testSettingUnknownFeatureIsIgnored() {
        let gate = makeGate()
        gate.setFeature("nope", enabled: true)
        XCTAssertEqual(gate.features.count, 4)
    }

    func testResetToDefaultsClearsStorage() {
        let storage = InMemoryFeatureStorage()
        let gate = makeGate(storage: storage)
        gate.setFeature("standalone", enabled: true)
        gate.resetToDefaults()

        XCTAssertFalse(gate.isEnabled("standalone"))
        XCTAssertTrue(storage.load().isEmpty)
    }

    // MARK: - Type-safe keys

    func testTypeSafeKeyMatchesStringLookup() {
        let gate = makeGate()
        XCTAssertEqual(gate.isEnabled(TestKey.root), gate.isEnabled("root"))

        gate.setFeature(TestKey.standalone, enabled: true)
        XCTAssertTrue(gate.isEnabled("standalone"))
    }

    // MARK: - Catalog validation

    func testValidateCatalogAcceptsMatchingCatalog() {
        XCTAssertEqual(FeatureGate.validateCatalog(makeCatalog(), against: TestKey.self), [])
    }

    func testValidateCatalogReportsMissingCaseAndUnknownDependency() {
        var catalog = makeCatalog()
        catalog.append(
            Feature(name: "orphan", description: "Orphan", implementationDate: Date(), dependency: "ghost", defaultValue: false)
        )
        let problems = FeatureGate.validateCatalog(catalog, against: TestKey.self)
        XCTAssertTrue(problems.contains { $0.contains("\"orphan\" has no matching key case") })
        XCTAssertTrue(problems.contains { $0.contains("depends on unknown \"ghost\"") })
    }
}
