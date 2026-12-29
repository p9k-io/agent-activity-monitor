import AAMCore
import Foundation
import Security
import Synchronization

/// Asks macOS who signed a program, and remembers the answer for as long as the file stays the same.
public final class CodeSignatures: SignatureSource {
  private static let unreadable = CodeSignature(signer: .unreadable, identifier: nil)

  private enum Knowledge {
    /// It was there when somebody asked, and nobody has read it yet.
    case unread
    case read(FileStamp, CodeSignature)
  }

  private let limit: Int
  private let files = Mutex<[String: Knowledge]>([:])

  /// - Parameter limit: How many files are remembered. A Mac runs about a thousand programs, but
  ///   whoever builds some leaves new files behind all day.
  public init(limit: Int = 4096) {
    self.limit = limit
  }

  public func known(_ path: String) -> CodeSignature? {
    let known = files.withLock { $0[path] }
    // Right after the start every look asks about hundreds of programs that nobody has read yet.
    // Whether such a file still is there takes a fifth of the time to tell that `stat` takes.
    if case .unread = known, access(path, F_OK) == 0 { return nil }
    guard let stamp = Self.stamp(of: path) else { return Self.unreadable }
    if case .read(stamp, let signature) = known { return signature }
    files.withLock { if $0[path] == nil { remember(.unread, about: path, in: &$0) } }
    return nil
  }

  public func read(_ path: String) -> CodeSignature {
    // Before the file, so that a change meanwhile is noticed the next time.
    guard let stamp = Self.stamp(of: path) else {
      // Then `known` must not take it for one that only has to be read.
      files.withLock { if case .unread = $0[path] { $0[path] = nil } }
      return Self.unreadable
    }
    if case .read(stamp, let signature) = files.withLock({ $0[path] }) { return signature }
    let (signer, identifier) = Self.signer(of: path)
    let signature = CodeSignature(
      signer: signer, identifier: identifier, file: signer == .unreadable ? nil : stamp)
    files.withLock { remember(.read(stamp, signature), about: path, in: &$0) }
    return signature
  }

  private func remember(
    _ knowledge: Knowledge, about path: String, in files: inout [String: Knowledge]
  ) {
    // Rare enough not to choose which ones to keep.
    if files.count >= limit { files.removeAll() }
    files[path] = knowledge
  }

  /// Nil when there is no file. Of some processes only the name is known, and a file of that name
  /// in the folder this one happens to run in is another one.
  private static func stamp(of path: String) -> FileStamp? {
    path.hasPrefix("/") ? FileStamp(path: path) : nil
  }

  // MARK: Reading

  private static func signer(of path: String) -> (signer: CodeSigner, identifier: String?) {
    var found: SecStaticCode?
    let status = SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &found)
    guard status == errSecSuccess, let code = found else {
      return (signer(refusedWith: status), nil)
    }
    // Only the program itself. What an application has beside it can be gigabytes, and leftovers
    // of an update in there are no reason for an alarm.
    let outcome = check(code, kSecCSDoNotValidateResources)
    let isSound = outcome == errSecSuccess
    let fields = information(about: code, isSound ? kSecCSSigningInformation : 0)
    let signer = isSound ? Self.signer(of: code, fields) : Self.signer(refusedWith: outcome)
    return (signer, fields[kSecCodeInfoIdentifier as String] as? String)
  }

  /// - Parameter code: A program that was found sound.
  private static func signer(of code: SecStaticCode, _ fields: [String: Any]) -> CodeSigner {
    if meets("anchor apple", code) { return .apple }
    // A certificate that anybody made for themselves is sound as well, whatever name is on it.
    let certificates = fields[kSecCodeInfoCertificates as String] as? [SecCertificate]
    guard meets("anchor apple generic", code),
      let name = certificates?.first.flatMap(SecCertificateCopySubjectSummary)
    else { return .localOnly }
    return CodeSigner(
      certificate: name as String, team: fields[kSecCodeInfoTeamIdentifier as String] as? String,
      identifier: fields[kSecCodeInfoIdentifier as String] as? String)
  }

  /// Whether a signature that was found sound is from whom the text says.
  private static func meets(_ text: String, _ code: SecStaticCode) -> Bool {
    var requirement: SecRequirement?
    SecRequirementCreateWithString(text as CFString, [], &requirement)
    return requirement.map { check(code, kSecCSBasicValidateOnly, $0) } == errSecSuccess
  }

  /// It never waits for the network. macOS looks at the certificates of a program once and keeps
  /// the answer, so this has to come before anything else that needs them. Otherwise macOS may ask
  /// a server of Apple's whether they still hold, and whoever is on the way there learns whose
  /// programs run on this Mac.
  private static func check(
    _ code: SecStaticCode, _ flags: UInt32, _ requirement: SecRequirement? = nil
  ) -> OSStatus {
    let flags = SecCSFlags(rawValue: flags)
    return SecStaticCodeCheckValidity(code, flags.union(.noNetworkAccess), requirement)
  }

  /// What the signature says of a program that was checked before. macOS needs the certificates for
  /// this too, whether anybody asks for them or not.
  private static func information(about code: SecStaticCode, _ flags: UInt32) -> [String: Any] {
    var information: CFDictionary?
    SecCodeCopySigningInformation(code, SecCSFlags(rawValue: flags), &information)
    return information as? [String: Any] ?? [:]
  }

  /// What it means that macOS does not accept a program.
  static func signer(refusedWith status: OSStatus) -> CodeSigner {
    switch status {
    case errSecCSUnsigned: .unsigned
    // From here on up it is an error of the file system, with this number added to it.
    case errSecCSStaticCodeNotFound, errSecCSSignatureNotVerifiable, 100_000...: .unreadable
    // Nobody vouches for the certificate, which says nothing about the file.
    case OSStatus(CSSMERR_TP_NOT_TRUSTED): .localOnly
    default: .invalid(status: status)
    }
  }
}
