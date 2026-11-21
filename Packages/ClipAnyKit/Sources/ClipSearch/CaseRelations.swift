import ClipShared
import Foundation

/// Which Unicode scalars a case-insensitive comparison can relate (NFR-02, NFR-07).
///
/// Exact search is defined by Foundation's `range(of:options: [.caseInsensitive, .literal])`
/// (ADR-0005), which compares the case foldings of both strings scalar by scalar.
/// The case folding of a scalar `t` is made of scalars from its case folding and its
/// lowercase, uppercase and titlecase mappings (``targets(of:)``), and is `t` itself
/// when none of them changes it.
///
/// So if a text matches a query, then for every query scalar `q` some text scalar `t`
/// shares a folded scalar with `q`: `t` is `q`, a target of `q`, or a scalar with a
/// target in `{q} ∪ targets(q)` (``related(to:)``). A text with none of them can't
/// match, and Foundation never needs to be asked about it.
///
/// The table covers planes 0 and 1, where every cased script is encoded; no scalar
/// above U+1FFFF has a case mapping (planes 2 and 3 are CJK ideographs, 14 is tags
/// and variation selectors, 15 and 16 are private use). `CaseRelationsTests` checks
/// the table against Foundation's folding of every scalar in those planes.
enum CaseRelations {
    /// The highest scalar value the table scans.
    static let highestCasedScalar: UInt32 = 0x1FFFF

    private struct Table {
        /// For each scalar a case operation changes: the other scalars its case
        /// folding and case mappings contain.
        var targets: [UInt32: [UInt32]] = [:]
        /// The inverse: for each such target, the scalars that map to it.
        var sources: [UInt32: [UInt32]] = [:]
    }

    /// Built once, on first use (about 15 ms); `SearchIndex` warms it off the main actor.
    private static let table: Table = {
        var table = Table()
        for value in UInt32(0) ... highestCasedScalar {
            guard let scalar = Unicode.Scalar(value) else { continue }
            let properties = scalar.properties
            guard properties.changesWhenCaseFolded || properties.changesWhenCaseMapped else { continue }
            let mappings = [
                String(scalar).folding(options: .caseInsensitive, locale: nil),
                properties.lowercaseMapping,
                properties.uppercaseMapping,
                properties.titlecaseMapping,
            ]
            var targets: [UInt32] = []
            for mapping in mappings {
                for target in mapping.unicodeScalars where target != scalar && !targets.contains(target.value) {
                    targets.append(target.value)
                }
            }
            guard !targets.isEmpty else { continue }
            table.targets[value] = targets
            for target in targets {
                table.sources[target, default: []].append(value)
            }
        }
        return table
    }()

    /// Builds the table now (it is built on first use otherwise).
    static func warmUp() {
        _ = table.targets.count
    }

    /// The other scalars `scalar`'s case folding and case mappings contain (empty
    /// when no case operation changes it).
    static func targets(of scalar: Unicode.Scalar) -> [UInt32] {
        table.targets[scalar.value] ?? []
    }

    /// Every scalar whose case folding can share a scalar with `scalar`'s: the
    /// scalar itself, its targets, and every scalar with a target among those.
    static func related(to scalar: Unicode.Scalar) -> Set<UInt32> {
        let table = table
        var related: Set<UInt32> = [scalar.value]
        let folded = [scalar.value] + (table.targets[scalar.value] ?? [])
        for value in folded {
            related.insert(value)
            related.formUnion(table.sources[value] ?? [])
        }
        return related
    }
}

/// Non-ASCII scalars that a text must contain to match a query (``CaseRelations``):
/// for each anchor, at least one of its related scalars. One pass over the text's
/// UTF-8 decides, skipping ASCII eight bytes at a time.
///
/// Used for exact search (every query scalar is required) and for regex search (the
/// literal scalars every match of the pattern contains, ``RegexSearchEngine``).
struct ScalarAnchors {
    /// At most this many anchors are checked; one is usually decisive.
    static let maxAnchors = 4

    /// Each related scalar with the bit of every anchor it stands for.
    private let members: ContiguousArray<(value: UInt32, mask: UInt8)>
    private let allAnchors: UInt8

    /// Anchors on the scalars of `query`, every one of which a matching text must
    /// contain (up to case).
    init?(_ query: String) {
        self.init(required: query.unicodeScalars)
    }

    /// `nil` when no required scalar makes a useful anchor: one whose related scalars
    /// are all non-ASCII (ASCII ones are in nearly every text).
    init?(required scalars: some Sequence<Unicode.Scalar>) {
        var seen: Set<UInt32> = []
        let alternatives = scalars.lazy
            .filter { !$0.isASCII && seen.insert($0.value).inserted }
            .map { CaseRelations.related(to: $0) }
        self.init(alternatives: alternatives)
    }

    /// Anchors given as sets of alternatives: a matching text contains at least one
    /// scalar of every set. Sets with an ASCII scalar are skipped (not useful), and
    /// at most ``maxAnchors`` are used. `nil` when none is left.
    init?(alternatives: some Sequence<Set<UInt32>>) {
        var masks: [UInt32: UInt8] = [:]
        var count = 0
        for related in alternatives where !related.isEmpty && related.allSatisfy({ $0 >= 0x80 }) {
            for value in related {
                masks[value, default: 0] |= UInt8(1) << count
            }
            count += 1
            if count == Self.maxAnchors {
                break
            }
        }
        guard count > 0 else { return nil }
        members = ContiguousArray(masks.map { (value: $0.key, mask: $0.value) })
        allAnchors = UInt8.max >> (8 - count)
    }

    /// Whether the document's title, text or OCR text may match.
    func mayMatch(_ document: SearchDocument) -> Bool {
        mayMatch(document.title) || mayMatch(document.text) || document.ocrText.map(mayMatch) == true
    }

    /// Whether `text` contains a related scalar of every anchor. `true` when its
    /// UTF-8 isn't contiguous (the caller then asks Foundation).
    func mayMatch(_ text: String) -> Bool {
        text.utf8.withContiguousStorageIfAvailable(scan) ?? true
    }

    private func scan(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        guard let base = bytes.baseAddress else { return false }
        let count = bytes.count
        var found: UInt8 = 0
        var index = 0
        while index < count {
            if index + 8 <= count, Self.isASCII(word: base + index) {
                index += 8
                continue
            }
            let lead = base[index]
            guard lead >= 0x80 else {
                index += 1
                continue
            }
            // Strings hold valid UTF-8: a lead byte and its continuation bytes.
            let (value, length) = Self.decode(base, at: index, lead: lead, count: count)
            for member in members where member.value == value {
                found |= member.mask
                if found == allAnchors {
                    return true
                }
            }
            index += length
        }
        return false
    }

    /// Whether the eight bytes at `pointer` are all ASCII.
    private static func isASCII(word pointer: UnsafePointer<UInt8>) -> Bool {
        UnsafeRawPointer(pointer).loadUnaligned(as: UInt64.self) & 0x8080_8080_8080_8080 == 0
    }

    /// The scalar value at `index` and its length in bytes.
    private static func decode(_ base: UnsafePointer<UInt8>, at index: Int, lead: UInt8, count: Int) -> (UInt32, Int) {
        let length = lead >= 0xF0 ? 4 : lead >= 0xE0 ? 3 : lead >= 0xC0 ? 2 : 1
        guard length > 1, index + length <= count else { return (UInt32(lead), 1) }
        var value = UInt32(lead) & (0xFF >> (length + 1))
        for offset in 1 ..< length {
            value = value << 6 | UInt32(base[index + offset] & 0x3F)
        }
        return (value, length)
    }
}
