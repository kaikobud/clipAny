import GRDB

/// The schema history (architecture §4.1, §4.6).
enum Migrations {
    static let v1Initial = "v1_initial"

    /// Every identifier this build knows, in order.
    static let identifiers = [v1Initial]

    static func registerAll(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration(v1Initial) { database in
            try database.execute(sql: v1Schema)
        }
    }

    /// Schema v1 (M1), exactly as in architecture §4.1.
    static let v1Schema = """
    CREATE TABLE item (
      id               INTEGER PRIMARY KEY AUTOINCREMENT,
      kind             TEXT    NOT NULL CHECK (kind IN ('text','richText','image','file','color')),
      title            TEXT    NOT NULL,
      searchText       TEXT    NOT NULL,
      ocrText          TEXT,
      contentHash      BLOB    NOT NULL UNIQUE,
      customTitle      TEXT,
      isPinned         INTEGER NOT NULL DEFAULT 0,
      pinKey           TEXT,
      pinOrder         INTEGER,
      copyCount        INTEGER NOT NULL DEFAULT 1,
      firstCopiedAt    REAL    NOT NULL,
      lastCopiedAt     REAL    NOT NULL,
      sourceBundleID   TEXT,
      sourceName       TEXT,
      sourceIsRemote   INTEGER NOT NULL DEFAULT 0,
      byteSize         INTEGER NOT NULL,
      imageWidth       INTEGER,
      imageHeight      INTEGER,
      thumbnail        BLOB,
      colorHex         TEXT,
      fileCount        INTEGER NOT NULL DEFAULT 0
    );
    CREATE UNIQUE INDEX item_pinKey          ON item(pinKey)   WHERE pinKey IS NOT NULL;
    CREATE INDEX        item_pin_lastCopied  ON item(isPinned, lastCopiedAt DESC);
    CREATE INDEX        item_pin_firstCopied ON item(isPinned, firstCopiedAt);
    CREATE INDEX        item_pin_copyCount   ON item(isPinned, copyCount DESC, lastCopiedAt DESC);
    CREATE INDEX        item_pinOrder        ON item(pinOrder) WHERE isPinned = 1;

    CREATE TABLE representation (
      id          INTEGER PRIMARY KEY AUTOINCREMENT,
      itemId      INTEGER NOT NULL REFERENCES item(id) ON DELETE CASCADE,
      pbIndex     INTEGER NOT NULL,
      type        TEXT    NOT NULL,
      ordinal     INTEGER NOT NULL,
      inlineData  BLOB,
      blobName    TEXT,
      byteSize    INTEGER NOT NULL,
      CHECK ((inlineData IS NULL) <> (blobName IS NULL)),
      UNIQUE (itemId, pbIndex, type)
    );
    CREATE INDEX representation_itemId   ON representation(itemId);
    CREATE INDEX representation_blobName ON representation(blobName) WHERE blobName IS NOT NULL;
    """
}
