// Prints the base64 EdDSA public key of the Sparkle private key in SPARKLE_ED_PRIVATE_KEY, so the
// release can refuse a key that does not sign for SUPublicEDKey. Sparkle exports a 32-byte seed,
// or a legacy 96-byte private key followed by its 32-byte public key.
import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}

guard let encoded = ProcessInfo.processInfo.environment["SPARKLE_ED_PRIVATE_KEY"],
      let key = Data(base64Encoded: encoded.trimmingCharacters(in: .whitespacesAndNewlines)) else {
    fail("SPARKLE_ED_PRIVATE_KEY is missing or not base64.")
}
switch key.count {
case 32:
    let seed = try Curve25519.Signing.PrivateKey(rawRepresentation: key)
    print(seed.publicKey.rawRepresentation.base64EncodedString())
case 96:
    print(key.suffix(32).base64EncodedString())
default:
    fail("SPARKLE_ED_PRIVATE_KEY holds \(key.count) bytes, not a Sparkle EdDSA key.")
}
