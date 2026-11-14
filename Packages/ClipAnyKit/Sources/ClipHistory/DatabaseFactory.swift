import GRDB

/// Connection configuration and the schema migrator (ADR-0001, architecture §4).
enum DatabaseFactory {
    /// Applied to every connection, writer and readers alike.
    static func configuration() -> Configuration {
        var config = Configuration()
        config.label = "clipAny.history"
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
