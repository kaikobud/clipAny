import Foundation
import XCTest

/// The NFR budgets of the app-hosted performance tests (architecture §10), scaled
/// by `PERF_BUDGET_MULTIPLIER` (1.0 unless set; CI's perf job uses 1.5, ADR-0012 §8).
/// `make perf` passes it to the test host as `TEST_RUNNER_PERF_BUDGET_MULTIPLIER`.
enum PerfBudget {
    /// NFR-01: the popup opens in under 100 ms (median) with 1,000 items.
    static let popupOpenMilliseconds = 100.0
    /// NFR-03: idle CPU under 1%.
    static let idleCPUPercent = 1.0
    /// NFR-04: the footprint stays under 80 MB with 1,000 text items.
    static let footprintMegabytes = 80.0
    /// EC-02 (human decision of 2026-11-23): NFR-04 + 30 MB after an 8K image's preview
    /// closed and a later copy replaced the image on the pasteboard.
    static let largeImageFootprintMegabytes = footprintMegabytes + 30
    /// NFR-05 / NFR-06: no main-thread gap of 250 ms or more.
    static let hangMilliseconds = 250.0
    /// NFR-19 (human decision of 2026-11-23): with 9,999 items and 100 images and a
    /// cold file cache, from the process start: the status item within 1 s, the popup
    /// window in its loading state within 300 ms, and the history listed within 1 s.
    static let launchToStatusItemMilliseconds = 1000.0
    static let launchToFirstPopupMilliseconds = 300.0
    static let launchToHistoryListedMilliseconds = 1000.0

    /// The multiplier in effect. Fails the test (and uses 1.0) if it isn't a positive number.
    static func multiplier(file: StaticString = #filePath, line: UInt = #line) -> Double {
        guard let value = PerfEnvironment.multiplier() else {
            XCTFail("\(PerfEnvironment.multiplierKey) must be a positive number", file: file, line: line)
            return 1.0
        }
        return value
    }

    /// `base` × the multiplier.
    static func scaled(_ base: Double, file: StaticString = #filePath, line: UInt = #line) -> Double {
        base * multiplier(file: file, line: line)
    }
}
