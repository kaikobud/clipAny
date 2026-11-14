import os

/// `os.Logger` categories (architecture §6). The subsystem is the bundle identifier.
public enum LogCategory: String, Sendable, CaseIterable {
    case app, monitor, store, search, popup, menuBar, hotkeys, paster, permissions, settings, updates, intents, perf
}

/// Logger factory. **Clipboard content is never logged** (architecture §6): only
/// kinds, byte counts, type identifiers and item ids; any user string is
/// interpolated with `privacy: .private`.
public enum Log {
    public static func logger(_ category: LogCategory, config: AppConfig = .current) -> Logger {
        let identity = identity(category, config: config)
        return Logger(subsystem: identity.subsystem, category: identity.category)
    }

    /// The subsystem and category a logger for `category` uses.
    public static func identity(_ category: LogCategory, config: AppConfig = .current) -> (subsystem: String, category: String) {
        (config.bundleIdentifier, category.rawValue)
    }
}
