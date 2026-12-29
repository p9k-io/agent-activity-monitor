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

  /// The smallest program that is signed with a certificate somebody made for themselves.
  private func forgedProgram(_ name: String = "forged") throws -> URL {
    let file = folder.url.appending(path: name)
    try #require(Data(base64Encoded: Self.forged, options: .ignoreUnknownCharacters))
      .write(to: file)
    return file
  }

  /// Changes one byte of a file, the one in the middle when no other is named, and leaves its size
  /// as it is.
  private func damage(_ file: URL, at place: UInt64? = nil) throws {
    let handle = try FileHandle(forUpdating: file)
    let place = try place ?? handle.seekToEnd() / 2
    try handle.seek(toOffset: place)
    let byte = try #require(try handle.read(upToCount: 1)?.first)
    try handle.seek(toOffset: place)
    try handle.write(contentsOf: [~byte])
    try handle.close()
  }

  // MARK: Who signed

  @Test func `a program of macOS is signed by Apple`() {
    #expect(
      signatures.read("/bin/ls")
        == CodeSignature(
          signer: .apple, identifier: "com.apple.ls", file: FileStamp(path: "/bin/ls")))
  }

  /// The smallest program among the applications here that somebody else than Apple gives away
  /// outside the App Store. Which ones there are differs from Mac to Mac.
  private static let download: String? = {
    let text = """
      anchor apple generic and certificate leaf[subject.CN] = "Developer ID Application: "* \
      and !(certificate leaf[subject.CN] = "Developer ID Application: Apple Inc."*)
      """
    var requirement: SecRequirement?
    SecRequirementCreateWithString(text as CFString, [], &requirement)
    let folder = "/Applications/"
    let programs = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
      .compactMap { Bundle(path: folder + $0)?.executablePath }
      .compactMap { path in FileStamp(path: path).map { (path: path, size: $0.size) } }
    return programs.sorted { $0.size < $1.size }.first { program in
      var code: SecStaticCode?
      SecStaticCodeCreateWithPath(URL(filePath: program.path) as CFURL, [], &code)
      let flags = SecCSFlags(rawValue: kSecCSBasicValidateOnly).union(.noNetworkAccess)
      return code.map { SecStaticCodeCheckValidity($0, flags, requirement) } == errSecSuccess
    }?.path
  }()

  @Test(.enabled(if: download != nil, "needs an application from outside the App Store"))
  func `a program from outside the App Store is signed by whoever gives it away`() throws {
    let program = try #require(Self.download)
    let (codesign, output) = (Process(), Pipe())
    codesign.executableURL = URL(filePath: "/usr/bin/codesign")
    codesign.arguments = ["--display", "--verbose=2", program]
    codesign.standardError = output
    try codesign.run()
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    codesign.waitUntilExit()
    let identifier = try #require(text.firstMatch(of: /\nIdentifier=(.+)\n/)?.1)
    let certificate = try #require(
      text.firstMatch(of: /\nAuthority=Developer ID Application: (.+) \((.+)\)\n/))

    #expect(
      signatures.read(program)
        == CodeSignature(
          signer: .developer(name: String(certificate.1), team: String(certificate.2)),
          identifier: String(identifier), file: FileStamp(path: program)))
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
    // Whoever has something to say about the file can tell it from the one before.
    #expect(damaged.file == FileStamp(path: copy.path))
    #expect(damaged.file != sound.file)
  }

  /// A program looks for the application it belongs to beside itself. Nobody has changed anything
  /// about one that was copied out of there, and macOS says the same as when somebody has.
  @Test func `a program copied out of its application looks like one from a changed one`() throws {
    let application = folder.url.appending(path: "Example.app")
    let program = try folder.directory("Example.app/Contents/MacOS").appending(path: "example")
    try FileManager.default.copyItem(at: Helper.url, to: program)
    let description = ["CFBundleExecutable": "example", "CFBundleIdentifier": "com.example.app"]
    func describe(_ fields: [String: String]) throws {
      try PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0)
        .write(to: application.appending(path: "Contents/Info.plist"))
    }
    try describe(description)
    let sign = Process()
    sign.executableURL = URL(filePath: "/usr/bin/codesign")
    sign.arguments = ["--force", "--sign", "-", application.path]
    sign.standardError = FileHandle.nullDevice
    try sign.run()
    sign.waitUntilExit()
    #expect(signatures.read(program.path).signer == .localOnly)
    let changed = CodeSigner.invalid(status: errSecCSInfoPlistFailed)

    let copy = folder.url.appending(path: "example")
    try FileManager.default.copyItem(at: program, to: copy)
    #expect(signatures.read(copy.path).signer == changed)

    try describe(description.merging(["CFBundleName": "Example"]) { $1 })
    #expect(CodeSignatures().read(program.path).signer == changed)
  }

  @Test func `a certificate anybody can make tells nothing, whatever name is on it`() throws {
    let file = try forgedProgram()

    #expect(
      signatures.read(file.path)
        == CodeSignature(
          signer: .localOnly, identifier: "com.example.forged", file: FileStamp(path: file.path)))
  }

  @Test func `a script is not signed`() throws {
    let script = try folder.file("run", "#!/bin/sh\n")

    #expect(
      signatures.read(script.path)
        == CodeSignature(signer: .unsigned, identifier: nil, file: FileStamp(path: script.path)))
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

  // MARK: Nothing leaves this Mac

  /// macOS looks at a certificate once and keeps the answer. Each time it says in its own log
  /// whether it had to do without the network, and the helper reads that.
  @Test func `a signature is read without leave to use the network`() throws {
    let changed = try forgedProgram("changed")
    // A part of its header that means nothing, so that all the rest is read as before.
    try damage(changed, at: 28)
    let files = ["/bin/ls", try forgedProgram().path, changed.path]
    let (helper, output) = (Process(), Pipe())
    helper.executableURL = Helper.url.deletingLastPathComponent()
      .appending(path: "aam-signature-helper")
    helper.arguments = files
    helper.standardOutput = output
    try helper.run()
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    helper.waitUntilExit()

    guard helper.terminationStatus != 75 else {
      withKnownIssue("Nobody could look: the log of macOS has not shown it in time, or not at all.")
      {
        Issue.record("A Mac with a lot to do takes longer, and only an administrator may read it.")
      }
      return
    }
    #expect(helper.terminationStatus == 0)
    let looks = text.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
      .map { $0.split(separator: " ") }
    #expect(
      looks.first?.contains("NO") == true,
      "Not even the wrong order is noticed, so this shows nothing.")
    #expect(looks.count == files.count + 1)
    for (file, looks) in zip(files, looks.dropFirst()) {
      #expect(looks.contains("YES") && !looks.contains("NO"), "\(file)")
    }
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

  @Test func `a program that is gone before anybody has read it is told at once`() throws {
    let copy = try copyOfHelper()
    let unreadable = CodeSignature(signer: .unreadable, identifier: nil)
    #expect(signatures.known(copy.path) == nil)
    #expect(signatures.known(copy.path) == nil)

    let aside = folder.url.appending(path: "aside")
    try FileManager.default.moveItem(at: copy, to: aside)
    #expect(signatures.known(copy.path) == unreadable)

    try FileManager.default.moveItem(at: aside, to: copy)
    #expect(signatures.known(copy.path) == nil)
    let signature = signatures.read(copy.path)
    #expect(signature.signer == .localOnly)
    #expect(signatures.known(copy.path) == signature)
  }

  /// Right after the start that is asked about hundreds of programs at every look.
  @Test func `whether a program nobody has read is still there takes less than to look at it`()
    throws
  {
    let files = try (0..<300).map { try folder.file("program-\($0)", "#!/bin/sh\n").path }
    func time(_ signatures: CodeSignatures) -> UInt64 {
      let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      for file in files { #expect(signatures.known(file) == nil) }
      return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
    }

    let times = (0..<10).map { _ in
      let signatures = CodeSignatures()
      return (first: time(signatures), later: time(signatures))
    }

    #expect(times.map(\.later).min()! * 3 < times.map(\.first).min()! * 2)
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

  /// A program whose certificate anybody could make. On it stands
  /// `Developer ID Application: Example Inc. (ABCDE12345)`.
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
