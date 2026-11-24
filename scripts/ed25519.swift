// Ed25519 helper for scripts/make-appcast.sh (T-088), with CryptoKit and so independent
// of Sparkle's own tools. Never touches the Keychain; a private key is only read from
// standard input or written to standard output.
//
//   generate                        a new key pair: "<private> <public>", base64
//   public                          the public key of the private key on standard input
//   verify <public> <sig> <file>    exit 0 when the signature of the file is good
import CryptoKit
import Foundation

enum HelperError: Error {
    case usage
    case badInput(String)
}

func decode(_ text: String, _ name: String) throws -> Data {
    guard let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
        throw HelperError.badInput("\(name) is not base64")
    }
    return data
}

func write(_ text: String, to handle: FileHandle = .standardOutput) {
    handle.write(Data((text + "\n").utf8))
}

func run(_ arguments: [String]) throws -> Int32 {
    switch arguments.first {
    case "generate":
        let key = Curve25519.Signing.PrivateKey()
        write("\(key.rawRepresentation.base64EncodedString()) \(key.publicKey.rawRepresentation.base64EncodedString())")
        return 0
    case "public":
        guard let input = String(bytes: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8) else {
            throw HelperError.badInput("the private key is not text")
        }
        let key = try Curve25519.Signing.PrivateKey(rawRepresentation: decode(input, "the private key"))
        write(key.publicKey.rawRepresentation.base64EncodedString())
        return 0
    case "verify" where arguments.count == 4:
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: decode(arguments[1], "the public key"))
        let content = try Data(contentsOf: URL(fileURLWithPath: arguments[3]))
        return try key.isValidSignature(decode(arguments[2], "the signature"), for: content) ? 0 : 1
    default:
        throw HelperError.usage
    }
}

do {
    try exit(run(Array(CommandLine.arguments.dropFirst())))
} catch {
    // Never quotes the input: it may be a private key.
    write("ed25519: \(error is HelperError ? "\(error)" : "invalid key or file")", to: .standardError)
    exit(2)
}
