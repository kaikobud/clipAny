import Foundation
import Testing

/// ADR-0004 rules 1–2, NFR-08: the resolved dependency graph (transitive packages
/// included) is exactly GRDB, KeyboardShortcuts and Sparkle (T-042).
struct DependencyAuditTests {
    static let allowlist: Set<String> = ["grdb.swift", "keyboardshortcuts", "sparkle"]

    private struct Pin: Decodable {
        let identity: String
        let location: String
    }

    private struct Resolved: Decodable {
        let pins: [Pin]
    }

    /// The package identities a `Package.resolved` (format v2 or v3) pins.
    static func identities(inResolved data: Data) throws -> Set<String> {
        try Set(JSONDecoder().decode(Resolved.self, from: data).pins.map { $0.identity.lowercased() })
    }

    /// Identities outside the allowlist and allowlisted ones that are missing.
    static func audit(_ identities: Set<String>) -> (unlisted: Set<String>, missing: Set<String>) {
        (identities.subtracting(allowlist), allowlist.subtracting(identities))
    }

    @Test func testResolvedPackagesAreAllowlisted() throws {
        let url = RepositoryRoot.url.appendingPathComponent("Packages/ClipAnyKit/Package.resolved")
        let identities = try Self.identities(inResolved: Data(contentsOf: url))
        #expect(identities == Self.allowlist, "Package.resolved pins \(identities.sorted())")

        // The manifest declares exactly those three, too.
        let manifestURL = RepositoryRoot.url.appendingPathComponent("Packages/ClipAnyKit/Package.swift")
        let manifest = try String(contentsOf: manifestURL, encoding: .utf8)
        let declared = manifest.components(separatedBy: .newlines).filter { $0.contains(".package(url:") }
        #expect(declared.count == 3)
        #expect(declared.contains { $0.contains("github.com/groue/GRDB.swift\"") })
        #expect(declared.contains { $0.contains("github.com/sindresorhus/KeyboardShortcuts\"") })
        #expect(declared.contains { $0.contains("github.com/sparkle-project/Sparkle\"") })
    }

    /// A seeded extra (transitive) package fails the audit, and so does a missing one.
    @Test func testAuditRejectsUnlistedOrMissingPackages() throws {
        let seeded = Data("""
        {"pins": [
          {"identity": "grdb.swift", "kind": "remoteSourceControl", "location": "https://github.com/groue/GRDB.swift", "state": {}},
          {"identity": "keyboardshortcuts", "kind": "remoteSourceControl", "location": "https://github.com/sindresorhus/KeyboardShortcuts", "state": {}},
          {"identity": "swift-analytics", "kind": "remoteSourceControl", "location": "https://example.invalid/swift-analytics", "state": {}}
        ], "version": 3}
        """.utf8)
        let audit = try Self.audit(Self.identities(inResolved: seeded))
        #expect(audit.unlisted == ["swift-analytics"])
        #expect(audit.missing == ["sparkle"])
        #expect(Self.audit(Self.allowlist) == ([], []))
    }
}
