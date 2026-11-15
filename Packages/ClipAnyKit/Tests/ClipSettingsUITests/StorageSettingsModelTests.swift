import ClipSettings
import ClipShared
import ClipTestSupport
import Testing
@testable import ClipSettingsUI

@MainActor
struct StorageSettingsModelTests {
    private let settings = TestSettings()
    private let maintenance = SpyMaintenance()
    private let clock = ManualClock()

    private func model() -> StorageSettingsModel {
        StorageSettingsModel(settings: settings.store, maintenance: maintenance, clock: clock)
    }

    /// F-35 AC3: 0 is stored as 1, 10,000 as 9,999.
    @Test func testHistorySizeFieldClamps() {
        let model = model()
        #expect(model.historySize == 200)
        model.historySize = 0
        #expect(model.historySize == 1)
        #expect(settings.store.historySize == 1)
        model.historySize = 10000
        #expect(model.historySize == 9999)
        #expect(settings.store.historySize == 9999)
        #expect(model.historySizeRange == 1 ... 9999)
    }

    /// F-35 AC2: lowering 200 → 50 asks the store to evict down to 50 within 1 s.
    @Test func testLoweringSizeAppliesRetentionWithin1s() async {
        let model = model()
        model.historySize = 50
        await clock.waitForSleepers()
        #expect(maintenance.retentionPolicies.isEmpty)

        clock.advance(by: StorageSettingsModel.retentionDelay)
        await model.pendingRetention?.value

        #expect(StorageSettingsModel.retentionDelay < .seconds(1))
        #expect(maintenance.retentionPolicies == [RetentionPolicy(historyLimit: 50, sort: settings.store.sortOrder)])
    }

    /// Stepping down several times evicts once, at the final value; raising never evicts.
    @Test func testRetentionRunsOnceForTheFinalValueAndNotWhenRaising() async {
        let model = model()
        model.historySize = 150
        model.historySize = 100
        await clock.waitForSleepers()
        clock.advance(by: StorageSettingsModel.retentionDelay)
        await model.pendingRetention?.value
        #expect(maintenance.retentionPolicies.map(\.historyLimit) == [100])

        model.historySize = 300
        #expect(maintenance.retentionPolicies.count == 1)
    }

    @Test func testDatabaseSizeLabel() async {
        let model = model()
        await model.refreshDatabaseSize()
        #expect(model.databaseSizeText?.isEmpty == false)
        maintenance.databaseSize = nil
        await model.refreshDatabaseSize()
        #expect(model.databaseSizeText == nil)
    }
}
