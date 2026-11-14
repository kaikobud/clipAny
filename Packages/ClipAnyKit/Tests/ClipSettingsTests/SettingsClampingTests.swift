import ClipSettings
import Foundation
import Testing

@MainActor
struct SettingsClampingTests {
    @Test func testHistorySizeClampsZeroToOne() {
        let suite = TestDefaults()
        defer { suite.remove() }
        let store = SettingsStore(defaults: suite.defaults)
        store.historySize = 0
        #expect(store.historySize == 1)
        #expect(suite.defaults.integer(forKey: SettingsKey.historySize.rawValue) == 1)
    }

    @Test func testHistorySizeClampsTenThousandTo9999() {
        let suite = TestDefaults()
        defer { suite.remove() }
        let store = SettingsStore(defaults: suite.defaults)
        store.historySize = 10000
        #expect(store.historySize == 9999)
        #expect(suite.defaults.integer(forKey: SettingsKey.historySize.rawValue) == 9999)
    }

    @Test func testCheckIntervalClampedTo100Through2000() {
        let suite = TestDefaults()
        defer { suite.remove() }
        let store = SettingsStore(defaults: suite.defaults)
        store.checkIntervalMs = 50
        #expect(store.checkIntervalMs == 100)
        store.checkIntervalMs = 5000
        #expect(store.checkIntervalMs == 2000)
        store.checkIntervalMs = 750
        #expect(store.checkIntervalMs == 750)
        #expect(store.captureRules.checkInterval == .milliseconds(750))
    }

    @Test func testAllRangedSettingsClamp() {
        let suite = TestDefaults()
        defer { suite.remove() }
        let store = SettingsStore(defaults: suite.defaults)
        let ranged: [(ReferenceWritableKeyPath<SettingsStore, Int>, ClosedRange<Int>)] = [
            (\.historySize, 1 ... 9999),
            (\.maxItemSizeMB, 1 ... 500),
            (\.expiryDays, 1 ... 365),
            (\.imageHeight, 16 ... 200),
            (\.previewDelayMs, 200 ... 10000),
            (\.recentCopyLength, 5 ... 60),
            (\.checkIntervalMs, 100 ... 2000),
        ]
        for (keyPath, range) in ranged {
            store[keyPath: keyPath] = range.lowerBound - 1
            #expect(store[keyPath: keyPath] == range.lowerBound, "\(keyPath) below range")
            store[keyPath: keyPath] = range.upperBound + 1
            #expect(store[keyPath: keyPath] == range.upperBound, "\(keyPath) above range")
            store[keyPath: keyPath] = range.lowerBound
            #expect(store[keyPath: keyPath] == range.lowerBound)
            store[keyPath: keyPath] = range.upperBound
            #expect(store[keyPath: keyPath] == range.upperBound)
        }

        // maxVisibleRows is 0 (unlimited) or 3…100.
        for (input, stored) in [(-5, 0), (0, 0), (1, 3), (2, 3), (3, 3), (50, 50), (100, 100), (101, 100)] {
            store.maxVisibleRows = input
            #expect(store.maxVisibleRows == stored, "maxVisibleRows \(input)")
        }
    }

    @Test func testOutOfRangeStoredValuesClampOnRead() {
        let suite = TestDefaults()
        defer { suite.remove() }
        // e.g. written with `defaults write` behind the app's back
        suite.defaults.set(0, forKey: SettingsKey.historySize.rawValue)
        suite.defaults.set(99999, forKey: SettingsKey.checkIntervalMs.rawValue)
        suite.defaults.set("not-a-mode", forKey: SettingsKey.searchMode.rawValue)
        suite.defaults.set("display:x", forKey: SettingsKey.popupScreen.rawValue)
        suite.defaults.set(Data("not json".utf8), forKey: SettingsKey.ignoredApps.rawValue)
        let store = SettingsStore(defaults: suite.defaults)
        #expect(store.historySize == 1)
        #expect(store.checkIntervalMs == 2000)
        #expect(store.searchMode == .exact)
        #expect(store.popupScreen == .active)
        #expect(store.ignoredApps.isEmpty)
    }
}
