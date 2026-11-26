import ClipSettings
import ClipShared
import Foundation
import Observation

/// Settings › Storage: saved content types (F-07), the history size (F-35) and the
/// sort order (F-36).
@MainActor
@Observable
public final class StorageSettingsModel {
    /// How long the size must stay unchanged before retention runs, so stepping
    /// through values doesn't evict at every step. Well within F-35 AC2's 1 s.
    public static let retentionDelay: Duration = .milliseconds(300)

    /// "12.3 MB", or `nil` until loaded.
    public private(set) var databaseSizeText: String?
    /// What the last export or import did (F-62), shown under its buttons.
    public internal(set) var transferMessage: String?

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private(set) weak var maintenance: (any SettingsMaintenanceActions)?
    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private(set) var pendingRetention: Task<Void, Never>?

    public init(settings: SettingsStore, maintenance: any SettingsMaintenanceActions, clock: any Clock<Duration> = ContinuousClock()) {
        self.settings = settings
        self.maintenance = maintenance
        self.clock = clock
    }

    /// History size, clamped to 1…9,999 (F-35 AC3). Lowering it evicts the surplus
    /// unpinned items shortly after (F-35 AC2).
    public var historySize: Int {
        get { settings.historySize }
        set {
            let old = settings.historySize
            settings.historySize = newValue
            if settings.historySize < old {
                scheduleRetention()
            }
        }
    }

    // MARK: Saved content types (F-07)

    /// "Save text": plain and rich text (and hex colours).
    public var saveText: Bool {
        get { settings.saveText }
        set { settings.saveText = newValue }
    }

    /// "Save images" (F-07 AC1).
    public var saveImages: Bool {
        get { settings.saveImages }
        set { settings.saveImages = newValue }
    }

    /// "Save files" (F-07 AC2).
    public var saveFiles: Bool {
        get { settings.saveFiles }
        set { settings.saveFiles = newValue }
    }

    // MARK: Sort order (F-36)

    /// "Sort by": Last copied by default. The popup list reorders live, and
    /// eviction removes the end of this order (F-36 AC2).
    public var sortOrder: ClipShared.SortOrder {
        get { settings.sortOrder }
        set { settings.sortOrder = newValue }
    }

    /// The menu's title for each order.
    public static func title(of order: ClipShared.SortOrder) -> String {
        switch order {
        case .lastCopied: String(
                localized: "Last copied",
                comment: "A sort order (Settings › Storage, F-36) and a preview metadata label (F-31)."
            )
        case .firstCopied: String(
                localized: "First copied",
                comment: "A sort order (Settings › Storage, F-36) and a preview metadata label (F-31)."
            )
        case .copyCount: String(localized: "Number of copies", comment: "Settings › Storage: a sort order (F-36).")
        }
    }

    public var historySizeRange: ClosedRange<Int> {
        SettingsDefaults.historySizeRange
    }

    // MARK: Automatic deletion (F-63)

    /// "Delete unpinned items older than": applied on launch and hourly, never at once, so
    /// that typing "30" doesn't delete everything older than 3 days.
    public var expiryEnabled: Bool {
        get { settings.expiryEnabled }
        set { settings.expiryEnabled = newValue }
    }

    /// Days, clamped to 1…365.
    public var expiryDays: Int {
        get { settings.expiryDays }
        set { settings.expiryDays = newValue }
    }

    public var expiryDaysRange: ClosedRange<Int> {
        SettingsDefaults.expiryDaysRange
    }

    public func refreshDatabaseSize() async {
        guard let bytes = await maintenance?.databaseSizeBytes() else {
            databaseSizeText = nil
            return
        }
        databaseSizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func scheduleRetention() {
        pendingRetention?.cancel()
        let clock = clock
        pendingRetention = Task { [weak self] in
            do {
                try await clock.sleep(for: Self.retentionDelay)
            } catch {
                return
            }
            guard let self else { return }
            await maintenance?.applyRetention(settings.captureRules.retention)
            await refreshDatabaseSize()
        }
    }
}
