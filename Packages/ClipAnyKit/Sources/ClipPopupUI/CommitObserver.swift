import CoreFoundation
import Foundation

/// Runs code right after the next Core Animation commit on the main run loop
/// (architecture §8, step 6: the `popupOpen` signpost ends there).
///
/// Core Animation commits the implicit transaction from a main run loop observer
/// (`beforeWaiting` and `exit`, order 2,000,000), after AppKit's display and layout
/// pass. An observer with a higher order runs after that commit in the same pass, so
/// the panel's first frame has been handed to the window server by then.
@MainActor
enum CommitObserver {
    /// Core Animation's commit observer order, plus one.
    static let order: CFIndex = 2_000_001

    /// Runs `body` once, after the next commit.
    static func afterNextCommit(_ body: @escaping @MainActor () -> Void) {
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        let observer = CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault, activities, false, order) { _, _ in
            // A main run loop observer runs on the main thread.
            MainActor.assumeIsolated { body() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
}
