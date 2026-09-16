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

    // MARK: - Categories and audiences

    private enum TestCategory: String, FeatureCategoryKey, CaseIterable {
        case core
        case experimental
        case professional
    }

    /// `root` is core, `child` is core *and* experimental, `grandchild` is
    /// professional, and `standalone` carries no category at all — so one catalogue
    /// covers a plain feature, a multiply-tagged one and an untagged one.
    private func makeCategorizedCatalog() -> [Feature] {
        [
            Feature(name: "root", description: "Root", implementationDate: Date(),
                    categories: [TestCategory.core], defaultValue: true),
            Feature(name: "child", description: "Child", implementationDate: Date(),
                    dependency: "root",
                    categories: [TestCategory.core, TestCategory.experimental],
                    defaultValue: true),
            Feature(name: "grandchild", description: "Grandchild", implementationDate: Date(),
                    dependency: "child", categories: [TestCategory.professional],
                    defaultValue: true),
            Feature(name: "standalone", description: "Standalone", implementationDate: Date(),
                    defaultValue: true),
        ]
    }

    private func makeCategorizedGate(_ audience: FeatureAudience) -> FeatureGate {
        FeatureGate(features: makeCategorizedCatalog(),
                    storage: InMemoryFeatureStorage(),
                    audience: audience)
    }

    func testFeatureHasNoCategoriesUnlessDeclared() {
        let gate = makeGate()
        XCTAssertEqual(gate.feature(named: "root")?.categories.isEmpty, true)
        XCTAssertEqual(gate.categories, [])
    }

    func testUnrestrictedAudienceLeavesEverythingAdjustable() {
        let gate = makeCategorizedGate(.unrestricted)
        for feature in gate.features {
            XCTAssertEqual(gate.access(feature.name), .adjustable, feature.name)
        }
        XCTAssertEqual(gate.visibleFeatures.count, 4)
    }

    func testHiddenCategoryRemovesTheCapabilityNotJustTheSwitch() {
        let gate = makeCategorizedGate(FeatureAudience([TestCategory.professional: .hidden]))
        XCTAssertEqual(gate.access("grandchild"), .hidden)
        XCTAssertFalse(gate.isEnabled("grandchild"))
        XCTAssertFalse(gate.visibleFeatures.contains { $0.name == "grandchild" })
        XCTAssertThrowsError(try gate.isFeatureEnabled("grandchild")) { error in
            XCTAssertEqual(error as? FeatureError, .withheld(name: "grandchild"))
        }
    }

    func testWithheldAncestorWithholdsItsDescendants() {
        // `child` is experimental; `grandchild` depends on it and is not.
        let gate = makeCategorizedGate(FeatureAudience([TestCategory.experimental: .hidden]))
        XCTAssertFalse(gate.isEnabled("grandchild"))
        XCTAssertThrowsError(try gate.isFeatureEnabled("grandchild")) { error in
            XCTAssertEqual(error as? FeatureError, .withheld(name: "child"))
        }
    }

    func testMostRestrictiveCategoryWins() {
        // `child` is in core (adjustable) and experimental (hidden).
        let gate = makeCategorizedGate(
            FeatureAudience([TestCategory.core: .adjustable, TestCategory.experimental: .hidden]))
        XCTAssertEqual(gate.access("child"), .hidden)
        XCTAssertEqual(gate.access("root"), .adjustable)
    }

    func testReadOnlyCategoryRefusesWrites() {
        let gate = makeCategorizedGate(FeatureAudience([TestCategory.professional: .readOnly]))
        XCTAssertEqual(gate.access("grandchild"), .readOnly)
        XCTAssertTrue(gate.visibleFeatures.contains { $0.name == "grandchild" })

        gate.setFeature("grandchild", enabled: false)
        XCTAssertTrue(gate.isEnabled("grandchild"))
        gate.toggleFeature("grandchild")
        XCTAssertTrue(gate.isEnabled("grandchild"))
    }

    func testUncategorizedFeatureFollowsTheUnlistedAccess() {
        let open = makeCategorizedGate(FeatureAudience([TestCategory.core: .hidden]))
        XCTAssertEqual(open.access("standalone"), .adjustable)

        let closed = makeCategorizedGate(
            FeatureAudience(categoryAccess: [:], unlistedAccess: .hidden))
        XCTAssertEqual(closed.access("standalone"), .hidden)
    }

    func testOnlyGrantsNamedCategoriesAndHidesTheRest() {
        let gate = makeCategorizedGate(.only([TestCategory.core.rawValue]))
        XCTAssertEqual(gate.access("root"), .adjustable)
        // `child` is core *and* experimental, and experimental is not on the list.
        XCTAssertEqual(gate.access("child"), .hidden)
        XCTAssertEqual(gate.access("grandchild"), .hidden)
        // An untagged feature is named by no category, so it falls to the hidden default.
        XCTAssertEqual(gate.access("standalone"), .hidden)
    }

    func testHidingWithholdsOnlyTheNamedCategories() {
        let gate = makeCategorizedGate(.hiding([TestCategory.experimental.rawValue]))
        XCTAssertEqual(gate.access("child"), .hidden)
        XCTAssertEqual(gate.access("root"), .adjustable)
        XCTAssertEqual(gate.access("standalone"), .adjustable)
    }

    func testChangingTheAudienceChangesWhatIsOnOffer() {
        let gate = makeCategorizedGate(.unrestricted)
        XCTAssertTrue(gate.isEnabled("grandchild"))
        gate.audience = FeatureAudience([TestCategory.professional: .hidden])
        XCTAssertFalse(gate.isEnabled("grandchild"))
        gate.audience = .unrestricted
        XCTAssertTrue(gate.isEnabled("grandchild"))
    }

    func testResetLeavesFeaturesTheUserMayNotAdjust() {
        let gate = makeCategorizedGate(FeatureAudience([TestCategory.professional: .readOnly]))
        // `standalone` defaults on and is the user's; move it, then reset.
        gate.setFeature("standalone", enabled: false)
        XCTAssertFalse(gate.isEnabled("standalone"))

        gate.resetToDefaults()
        XCTAssertTrue(gate.isEnabled("standalone"))
        XCTAssertTrue(gate.isEnabled("grandchild"))
    }

    func testCategoriesAreListedSortedAndQueryable() {
        let gate = makeCategorizedGate(.unrestricted)
        XCTAssertEqual(gate.categories, ["core", "experimental", "professional"])
        XCTAssertEqual(gate.features(inCategory: TestCategory.core).map(\.name), ["root", "child"])
        XCTAssertEqual(gate.features(inCategory: "professional").map(\.name), ["grandchild"])
        XCTAssertTrue(gate.feature(named: "child")?.isIn(TestCategory.experimental) == true)
        XCTAssertFalse(gate.feature(named: "root")?.isIn(TestCategory.experimental) == true)
    }

    func testValidateCategoriesReportsUnknownNames() {
        XCTAssertEqual(
            FeatureGate.validateCategories(makeCategorizedCatalog(), against: TestCategory.self), [])

        var catalog = makeCategorizedCatalog()
        catalog.append(Feature(name: "typo", description: "Typo", implementationDate: Date(),
                               categories: ["experimentl"], defaultValue: false))
        let problems = FeatureGate.validateCategories(catalog, against: TestCategory.self)
        XCTAssertEqual(problems, ["Feature \"typo\" is in unknown category \"experimentl\""])
    }

    func testFeatureDecodesWithoutACategoriesKey() throws {
        // A catalogue encoded before categories existed. Absent must mean none rather
        // than a decoding failure.
        let json = Data(("{\"name\":\"old\",\"description\":\"Old\","
                         + "\"implementationDate\":0,\"defaultValue\":true}").utf8)
        let decoded = try JSONDecoder().decode(Feature.self, from: json)
        XCTAssertEqual(decoded.categories, [])
        XCTAssertTrue(decoded.isEnabled)
        XCTAssertNil(decoded.dependency)
    }

    func testFeatureRoundTripsItsCategories() throws {
        // A whole-second date, so the comparison is about the categories rather than
        // about how many digits of a `Date()` survive a JSON Double.
        let original = Feature(name: "child", description: "Child",
                               implementationDate: Feature.date("2025-01-01"),
                               dependency: "root",
                               categories: [TestCategory.core, TestCategory.experimental],
                               defaultValue: true)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Feature.self, from: data)
        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.categories, ["core", "experimental"])
    }
}
