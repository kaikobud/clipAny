import GRDB

/// Connection configuration and the schema migrator (ADR-0001, architecture §4).
enum DatabaseFactory {
    /// Seconds; the longest reads (the whole list, the search index) take well under one.
    static let busyTimeout = 5.0

    /// Applied to every connection, writer and readers alike.
    static func configuration() -> Configuration {
        var config = Configuration()
        config.label = "clipAny.history"
        // The WAL truncation after a deletion and on quit needs every running read to
        // end (F-65). Without a timeout SQLite refuses it at once.
        config.busyMode = .timeout(busyTimeout)
        // Representation rows cascade with their item.
        config.foreignKeysEnabled = true
        config.prepareDatabase { database in
            // SQLite overwrites deleted content with zeros (F-65, NFR-13, EC-24).
            try database.execute(sql: "PRAGMA secure_delete = ON")
            try database.execute(sql: "PRAGMA foreign_keys = ON")
        }
        return config
    }

    /// Append-only, named migrations. A released migration is never edited (§4.6).
    static func migrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        Migrations.registerAll(in: &migrator)
        return migrator
    }
}
