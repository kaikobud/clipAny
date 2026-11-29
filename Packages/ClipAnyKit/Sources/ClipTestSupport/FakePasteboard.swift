import ClipShared
import Foundation
import os

/// A scriptable `RawPasteboard` (architecture §11).
///
/// - `copy(_:)` simulates another app copying: the change count advances and the
///   items are replaced.
/// - Counters prove what was read: ``dataReadCount`` is the number of
///   `data(itemIndex:type:)` calls, the only call that reads content (NFR-11).
/// - ``scheduleChangesDuringRead(_:replacingWith:)`` moves the change count during
///   the next read passes (EC-32).
/// - ``mainThreadAccessCount`` counts calls made on the main thread (NFR-05).
///
/// `Sendable` through a lock, so a test can keep scripting it while the
/// `PasteboardService` actor that owns it reads it.
public final class FakePasteboard: RawPasteboard, Sendable {
    private struct State {
        var changeCount = 0
        var items: [[TypedData]] = []
        var dataReadCount = 0
        var typeReadCount = 0
        var changeCountReadCount = 0
        var mainThreadAccessCount = 0
        var pendingMidReadChanges = 0
        var midReadItems: [[TypedData]]?
        /// Set when a read pass lists the item types; cleared by its first data read.
        var passStarted = false
        var writes: [[[TypedData]]] = []
        var clearCount = 0
        var access = PasteboardAccess.unrestricted
        var accessReadCount = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    public init(changeCount: Int = 0) {
        state.withLock { $0.changeCount = changeCount }
    }

    // MARK: Scripting

    /// Another app copies `items` (one array per pasteboard item). Returns the new change count.
    @discardableResult
    public func copy(_ items: [[TypedData]]) -> Int {
        state.withLock { state in
            state.changeCount += 1
            state.items = items
            return state.changeCount
        }
    }

    /// Another app copies `text` as `public.utf8-plain-text`, plus `extraTypes` (each
    /// with the same bytes, e.g. a privacy marker) in the same pasteboard item.
    @discardableResult
    public func copyText(_ text: String, extraTypes: [String] = []) -> Int {
        let data = Data(text.utf8)
        return copy([[TypedData(type: PasteboardType.plainText, data: data)] + extraTypes.map { TypedData(type: $0, data: data) }])
    }

    /// Another app empties the pasteboard (e.g. a password manager clearing it, F-42).
    @discardableResult
    public func externalClear() -> Int {
        copy([])
    }

    /// During each of the next `passes` read passes, the first data read advances the
    /// change count (and replaces the items with `items`, if given): another app
    /// copied while clipAny was reading (EC-32).
    public func scheduleChangesDuringRead(_ passes: Int, replacingWith items: [[TypedData]]? = nil) {
        state.withLock { state in
            state.pendingMidReadChanges = passes
            state.midReadItems = items
        }
    }

    // MARK: Probes

    public var items: [[TypedData]] {
        state.withLock { $0.items }
    }

    public var dataReadCount: Int {
        state.withLock { $0.dataReadCount }
    }

    /// macOS's clipboard access state the fake reports (T-111); each read is counted
    /// in ``accessReadCount``.
    public var access: PasteboardAccess {
        get {
            state.withLock { state in
                state.accessReadCount += 1
                return state.access
            }
        }
        set { state.withLock { $0.access = newValue } }
    }

    /// How often the access state was read.
    public var accessReadCount: Int {
        state.withLock { $0.accessReadCount }
    }

    /// Reads of `types` or `itemTypeLists`.
    public var typeReadCount: Int {
        state.withLock { $0.typeReadCount }
    }

    public var changeCountReadCount: Int {
        state.withLock { $0.changeCountReadCount }
    }

    public var mainThreadAccessCount: Int {
        state.withLock { $0.mainThreadAccessCount }
    }

    /// Every `write(_:)` call's items, in order.
    public var writes: [[[TypedData]]] {
        state.withLock { $0.writes }
    }

    /// The number of `clearContents()` calls.
    public var clearCount: Int {
        state.withLock { $0.clearCount }
    }

    // MARK: RawPasteboard

    public var changeCount: Int {
        access { state in
            state.changeCountReadCount += 1
            return state.changeCount
        }
    }

    public var types: [String]? {
        access { state in
            state.typeReadCount += 1
            var seen: Set<String> = []
            return state.items.joined().map(\.type).filter { seen.insert($0).inserted }
        }
    }

    public var itemTypeLists: [[String]] {
        access { state in
            state.typeReadCount += 1
            state.passStarted = true
            return state.items.map { $0.map(\.type) }
        }
    }

    public func data(itemIndex: Int, type: String) -> Data? {
        access { state in
            state.dataReadCount += 1
            let data = state.items.indices.contains(itemIndex)
                ? state.items[itemIndex].first { $0.type == type }?.data
                : nil
            defer { state.passStarted = false }
            if state.passStarted, state.pendingMidReadChanges > 0 {
                state.pendingMidReadChanges -= 1
                state.changeCount += 1
                if let replacement = state.midReadItems {
                    state.items = replacement
                }
            }
            return data
        }
    }

    public func write(_ items: [[TypedData]]) -> Int {
        access { state in
            state.writes.append(items)
            state.changeCount += 1
            state.items = items
            return state.changeCount
        }
    }

    public func clearContents() -> Int {
        access { state in
            state.clearCount += 1
            state.changeCount += 1
            state.items = []
            return state.changeCount
        }
    }

    private func access<T: Sendable>(_ body: @Sendable (inout State) -> T) -> T {
        let onMain = pthread_main_np() != 0
        return state.withLock { state in
            if onMain {
                state.mainThreadAccessCount += 1
            }
            return body(&state)
        }
    }
}
