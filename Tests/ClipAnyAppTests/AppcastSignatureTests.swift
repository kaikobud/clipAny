import CryptoKit
import Foundation
import Testing

/// NFR-17, F-55: what `scripts/make-appcast.sh` writes. The fixtures are its output for a
/// sample app, signed with a throwaway key that was never saved; `test-ed25519.pub` is
/// the public half. CryptoKit checks them, so the proof doesn't rest on Sparkle's tools.
struct AppcastSignatureTests {
    private struct Enclosure {
        let url: URL
        let length: Int
        let signature: Data
    }

    /// The enclosures of the appcast, read with their `sparkle:` attributes.
    private final class AppcastReader: NSObject, XMLParserDelegate {
        private(set) var attributes: [[String: String]] = []

        func parser(
            _: XMLParser,
            didStartElement name: String,
            namespaceURI _: String?,
            qualifiedName _: String?,
            attributes: [String: String]
        ) {
            if name == "enclosure" {
                self.attributes.append(attributes)
            }
        }
    }

    private func enclosures() throws -> [Enclosure] {
        let reader = AppcastReader()
        let parser = try XMLParser(data: RepositoryFiles.fixture("appcast-sample", "xml"))
        parser.delegate = reader
        #expect(parser.parse())
        return try reader.attributes.map { attributes in
            try Enclosure(
                url: #require(attributes["url"].flatMap(URL.init(string:))),
                length: #require(attributes["length"].flatMap(Int.init)),
                signature: #require(attributes["sparkle:edSignature"].flatMap { Data(base64Encoded: $0) })
            )
        }
    }

    private func publicKey() throws -> Curve25519.Signing.PublicKey {
        let text = try #require(String(bytes: RepositoryFiles.fixture("test-ed25519", "pub"), encoding: .utf8))
        let data = try #require(Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)))
        return try Curve25519.Signing.PublicKey(rawRepresentation: data)
    }

    @Test func testSignatureVerifiesWithPublicKey() throws {
        let archive = try RepositoryFiles.fixture("signed-sample", "zip")
        let enclosure = try #require(try enclosures().first)
        let key = try publicKey()
        #expect(enclosure.length == archive.count)
        #expect(key.isValidSignature(enclosure.signature, for: archive))

        // One changed byte, another key: refused.
        var changed = archive
        changed[changed.startIndex] ^= 1
        #expect(!key.isValidSignature(enclosure.signature, for: changed))
        #expect(!Curve25519.Signing.PrivateKey().publicKey.isValidSignature(enclosure.signature, for: archive))
    }

    @Test func testAppcastEnclosureIsHTTPS() throws {
        let enclosures = try enclosures()
        #expect(enclosures.count == 1)
        for enclosure in enclosures {
            #expect(enclosure.url.scheme == "https")
            #expect(enclosure.url.host?.isEmpty == false)
        }
    }
}
