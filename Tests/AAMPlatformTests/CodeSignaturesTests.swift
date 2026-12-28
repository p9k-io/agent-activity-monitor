import AAMCore
import Foundation
import Security
import Testing

@testable import AAMPlatform

struct CodeSignaturesTests {
  private let folder: TemporaryDirectory
  private let signatures = CodeSignatures()

  init() throws {
    folder = try TemporaryDirectory()
  }

  /// A copy of the test helper. It is never started.
  private func copyOfHelper(_ name: String = "copy") throws -> URL {
    let copy = folder.url.appending(path: name)
    try FileManager.default.copyItem(at: Helper.url, to: copy)
    return copy
  }

  /// Changes one byte in the middle of a file and leaves its size as it is.
  private func damage(_ file: URL) throws {
    let handle = try FileHandle(forUpdating: file)
    let middle = try handle.seekToEnd() / 2
    try handle.seek(toOffset: middle)
    let byte = try #require(try handle.read(upToCount: 1)?.first)
    try handle.seek(toOffset: middle)
    try handle.write(contentsOf: [~byte])
    try handle.close()
  }

  // MARK: Who signed

  @Test func `a program of macOS is signed by Apple`() {
    #expect(
      signatures.read("/bin/ls") == CodeSignature(signer: .apple, identifier: "com.apple.ls"))
  }

  @Test func `nobody vouches for a program that was built on this Mac`() {
    let signature = signatures.read(Helper.url.path)

    #expect(signature.signer == .localOnly)
    #expect(signature.identifier?.hasPrefix("aam-test-helper") == true)
  }

  @Test func `a program that is not what was signed any more has an invalid signature`() throws {
    let copy = try copyOfHelper()
    let sound = signatures.read(copy.path)
    #expect(sound.signer == .localOnly)

    try damage(copy)

    let damaged = signatures.read(copy.path)
    #expect(damaged.signer == .invalid(status: errSecCSSignatureFailed))
    #expect(damaged.identifier == sound.identifier)
  }

  @Test func `a certificate anybody can make tells nothing, whatever name is on it`() throws {
    let file = folder.url.appending(path: "forged")
    try #require(Data(base64Encoded: Self.forged, options: .ignoreUnknownCharacters))
      .write(to: file)

    #expect(
      signatures.read(file.path)
        == CodeSignature(signer: .localOnly, identifier: "com.example.forged"))
  }

  @Test(
    arguments: [
      ("com.apple.security.virtualization", "true", true),
      ("com.apple.security.hypervisor", "true", true),
      ("com.apple.vm.hypervisor", "true", true),
      ("com.apple.security.virtualization", "false", false),
      ("com.apple.security.network.server", "true", false),
      (nil, "", false),
    ] as [(String?, String, Bool)])
  func `the signature tells whether macOS lets a program run virtual machines`(
    right: String?, value: String, canRunMachines: Bool
  ) throws {
    let copy = try copyOfHelper()
    let rights = try folder.file(
      "rights.plist",
      """
      <?xml version="1.0" encoding="UTF-8"?>
      <plist version="1.0"><dict>\(right.map { "<key>\($0)</key><\(value)/>" } ?? "")</dict></plist>
      """)
    let codesign = Process()
    codesign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    codesign.arguments = ["--force", "--sign", "-", "--entitlements", rights.path, copy.path]
    codesign.standardError = FileHandle.nullDevice
    try codesign.run()
    codesign.waitUntilExit()
    try #require(codesign.terminationStatus == 0)

    let signature = signatures.read(copy.path)

    #expect(signature.signer == .localOnly)
    #expect(signature.canRunMachines == canRunMachines)
  }

  @Test func `a script is not signed`() throws {
    let script = try folder.file("run", "#!/bin/sh\n")

    #expect(
      signatures.read(script.path) == CodeSignature(signer: .unsigned, identifier: nil))
  }

  @Test func `of a file nobody can read nobody can tell`() throws {
    let locked = try copyOfHelper("locked")
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
    let unreadable = CodeSignature(signer: .unreadable, identifier: nil)

    #expect(signatures.read(locked.path) == unreadable)
    #expect(signatures.known(locked.path) == unreadable)
    // Of some processes only the name is known, and it must not be looked for just anywhere.
    for path in [folder.url.path + "/gone", "Package.swift", ""] {
      #expect(signatures.read(path) == unreadable)
      #expect(signatures.known(path) == unreadable)
    }
  }

  @Test(
    arguments: [
      (-67062, CodeSigner.unsigned),
      // Not found, not readable, and two errors of the file system that mean the same.
      (-67068, .unreadable), (-67060, .unreadable), (100_002, .unreadable), (100_013, .unreadable),
      // Not from anybody Apple knows.
      (-2_147_409_622, .localOnly),
      // Changed, cut off, and signed with a certificate Apple has taken back.
      (-67061, .invalid(status: -67061)), (-67045, .invalid(status: -67045)),
      (-2_147_409_652, .invalid(status: -2_147_409_652)),
    ] as [(Int32, CodeSigner)])
  func `an alarm is only raised about a file that was read`(status: Int32, signer: CodeSigner) {
    #expect(CodeSignatures.signer(refusedWith: status) == signer)
  }

  // MARK: What is remembered

  @Test func `a file is read once for as long as it stays the same`() throws {
    let copy = try copyOfHelper()
    func isUnchanged() throws {
      try FileManager.default.setAttributes([.modificationDate: epoch], ofItemAtPath: copy.path)
    }
    try isUnchanged()
    #expect(signatures.known(copy.path) == nil)
    let signature = signatures.read(copy.path)
    #expect(signatures.known(copy.path) == signature)

    // Nothing tells that this one was changed, so whoever reads it sees something else.
    try damage(copy)
    try isUnchanged()
    #expect(signatures.known(copy.path) == signature)
    #expect(signatures.read(copy.path) == signature)

    try FileManager.default.setAttributes(
      [.modificationDate: epoch.addingTimeInterval(1)], ofItemAtPath: copy.path)
    #expect(signatures.known(copy.path) == nil)
    #expect(signatures.read(copy.path) != signature)
  }

  @Test func `no more is remembered than the limit`() throws {
    let signatures = CodeSignatures(limit: 2)
    let files = try ["one", "two", "three"].map { try folder.file($0, "#!/bin/sh\n").path }

    #expect(files.prefix(2).map { signatures.read($0).signer } == [.unsigned, .unsigned])
    #expect(files.count { signatures.known($0) != nil } == 2)
    #expect(signatures.read(files[2]).signer == .unsigned)

    #expect(signatures.known(files[2]) != nil)
    #expect(files.count { signatures.known($0) != nil } <= 2)
  }

  /// The smallest program that is signed with a certificate somebody made for themselves. On it
  /// stands `Developer ID Application: Example Inc. (ABCDE12345)`.
  private static let forged = """
    z/rt/gwAAAEAAAAAAgAAAAIAAABYAAAAhQAAAAAAAAAZAAAASAAAAF9fTElOS0VESVQAAAAAAAAAAAAAAQAAAABAAAAAAAAA
    AAAAAAAAAACABAAAAAAAAAEAAAABAAAAAAAAAAAAAAAdAAAAEAAAAIAAAAAABAAAAAAAAAAAAAD63gzAAAAD9AAAAAIAAAAA
    AAAAHAABAAAAAACn+t4MAgAAAIsAAgQAAAAAAAAAAGsAAABYAAAAAAAAAAEAAACAIAIADAAAAAAAAAAAAAAAAAAAAAAAAAAA
    AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAGNvbS5leGFtcGxlLmZvcmdlZACEJ9ZJyW7z/8ISFkN4RC4xqexw5Htit5ys
    WO/+ZpUolPreCwEAAANNMIIDQQYJKoZIhvcNAQcCoIIDMjCCAy4CAQExDTALBglghkgBZQMEAgEwCwYJKoZIhvcNAQcBoIIB
    2zCCAdcwggF9oAMCAQICFAFVWMSW1pNfVmwKXpivLhwohV8ZMAoGCCqGSM49BAMCMD4xPDA6BgNVBAMMM0RldmVsb3BlciBJ
    RCBBcHBsaWNhdGlvbjogRXhhbXBsZSBJbmMuIChBQkNERTEyMzQ1KTAgFw0yNjEyMjcxODAxMTFaGA8yMTI2MTIwMzE4MDEx
    MVowPjE8MDoGA1UEAwwzRGV2ZWxvcGVyIElEIEFwcGxpY2F0aW9uOiBFeGFtcGxlIEluYy4gKEFCQ0RFMTIzNDUpMFkwEwYH
    KoZIzj0CAQYIKoZIzj0DAQcDQgAENlguMXdXsp2Zm/v74ht+XYqzY1eU01QZ1mvMwzyORYM5mjNqqN0zdAHZrWTJjbtE11C+
    X8jShrbz5J8HOo0ZCKNXMFUwDAYDVR0TAQH/BAIwADAOBgNVHQ8BAf8EBAMCB4AwFgYDVR0lAQH/BAwwCgYIKwYBBQUHAwMw
    HQYDVR0OBBYEFAEA3DrVc79zghgDeYMbtGiLPgIdMAoGCCqGSM49BAMCA0gAMEUCIQDo5pE9YE24vK2IzsJBSzxR9YQ1Bgw+
    WI5d7b1qa8FLbQIgJcOeoRF5ODz62/97VsPbj5tEmhHJr+U1Jb8ZTSgKl0IxggEsMIIBKAIBATBWMD4xPDA6BgNVBAMMM0Rl
    dmVsb3BlciBJRCBBcHBsaWNhdGlvbjogRXhhbXBsZSBJbmMuIChBQkNERTEyMzQ1KQIUAVVYxJbWk19WbApemK8uHCiFXxkw
    CwYJYIZIAWUDBAIBoGkwGAYJKoZIhvcNAQkDMQsGCSqGSIb3DQEHATAcBgkqhkiG9w0BCQUxDxcNMjYxMjI3MTgwMTExWjAv
    BgkqhkiG9w0BCQQxIgQgcUFa/mIQ56/g9f6fujDS95eSkpwZIItFOcPeRF3LMzEwCgYIKoZIzj0EAwIERzBFAiEAp+RQeaYw
    lzUgP/Vt8BL/PBjKLT3NgjMY2EAy/v+qsLMCIDTtCflvtFLMTjTFp2+p90X6/qdkQrvffKMCDI2eTrkxAAAAAAAAAAAAAAAA
    """
}
