// Run as a Swift script. Only the public key and detached signature may be shared.
import Foundation
import CryptoKit

func fail(_ message: String) -> Never { FileHandle.standardError.write(Data((message+"\n").utf8)); exit(1) }

let args = CommandLine.arguments
guard args.count == 3 || args.count == 4 else {
    fail("Usage: swift Tools/SignRelease.swift init|sign /private/path/update.key [image.dmg]")
}
let keyURL = URL(fileURLWithPath:args[2]).standardizedFileURL
let fileManager = FileManager.default
let key: Curve25519.Signing.PrivateKey
umask(0o077)
if args[1] == "init" && args.count == 3 {
    let parent = keyURL.deletingLastPathComponent()
    try fileManager.createDirectory(at:parent,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    key = Curve25519.Signing.PrivateKey()
    try key.rawRepresentation.write(to:keyURL,options:.withoutOverwriting)
} else if args[1] == "sign" && args.count == 4 {
    let attributes = try fileManager.attributesOfItem(atPath:keyURL.path)
    guard attributes[.type] as? FileAttributeType == .typeRegular,
          attributes[.ownerAccountID] as? UInt32 == getuid(),
          let mode = attributes[.posixPermissions] as? Int, mode & 0o077 == 0 else { fail("Expected a private signing key.") }
    key = try Curve25519.Signing.PrivateKey(rawRepresentation:Data(contentsOf:keyURL))
    let image = URL(fileURLWithPath:args[3])
    let payload = try Data(contentsOf:image)
    let signature = try key.signature(for:payload)
    guard key.publicKey.isValidSignature(signature,for:payload) else { fail("Signature failed self-test.") }
    try signature.write(to:image.appendingPathExtension("sig"),options:.withoutOverwriting)
} else { fail("Invalid signing command.") }
print(key.publicKey.rawRepresentation.base64EncodedString())
