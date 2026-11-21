import ClipShared

/// An `UpdateControlling` that records what it is asked (F-55). It never reaches
/// Sparkle or the network.
@MainActor
public final class SpyUpdater: UpdateControlling {
    public var automaticallyChecksForUpdates: Bool {
        didSet { automaticChecksWrites.append(automaticallyChecksForUpdates) }
    }

    public var canCheckForUpdates: Bool
    /// Every value written to ``automaticallyChecksForUpdates``, in order.
    public private(set) var automaticChecksWrites: [Bool] = []
    /// How often ``checkForUpdates()`` was called.
    public private(set) var checkCount = 0

    public init(automaticallyChecksForUpdates: Bool = true, canCheckForUpdates: Bool = true) {
        self.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        self.canCheckForUpdates = canCheckForUpdates
    }

    public func checkForUpdates() {
        checkCount += 1
    }
}
