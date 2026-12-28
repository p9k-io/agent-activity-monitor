import AAMCore
import Foundation
import Security
import Synchronization

/// Asks macOS who signed a program, and remembers the answer for as long as the file stays the same.
public final class CodeSignatures: SignatureSource {
  private static let unreadable = CodeSignature(signer: .unreadable, identifier: nil)
  /// Each of these lets a program run virtual machines. The last one is what the second was called
  /// before macOS 11.
  private static let machineRights = [
    "com.apple.security.virtualization", "com.apple.security.hypervisor", "com.apple.vm.hypervisor",
  ]

  private let limit: Int
  private let answers = Mutex<[String: (stamp: FileStamp, signature: CodeSignature)]>([:])

  /// - Parameter limit: How many answers are remembered. A Mac runs about a thousand programs, but
  ///   whoever builds some leaves new files behind all day.
  public init(limit: Int = 4096) {
    self.limit = limit
  }

  public func known(_ path: String) -> CodeSignature? {
    guard let stamp = Self.stamp(of: path) else { return Self.unreadable }
    return answer(for: path, stamp)
  }

  public func read(_ path: String) -> CodeSignature {
    // Before the file, so that a change meanwhile is noticed the next time.
    guard let stamp = Self.stamp(of: path) else { return Self.unreadable }
    if let known = answer(for: path, stamp) { return known }
    let signature = Self.signature(of: path)
    answers.withLock { answers in
      // Rare enough not to choose which ones to keep.
      if answers.count >= limit { answers.removeAll() }
      answers[path] = (stamp, signature)
    }
    return signature
  }

  private func answer(for path: String, _ stamp: FileStamp) -> CodeSignature? {
    answers.withLock { $0[path].flatMap { $0.stamp == stamp ? $0.signature : nil } }
  }

  /// Nil when there is no file. Of some processes only the name is known, and a file of that name
  /// in the folder this one happens to run in is another one.
  private static func stamp(of path: String) -> FileStamp? {
    path.hasPrefix("/") ? FileStamp(path: path) : nil
  }

  // MARK: Reading

  private static func signature(of path: String) -> CodeSignature {
    var found: SecStaticCode?
    let status = SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &found)
    guard status == errSecSuccess, let code = found else {
      return CodeSignature(signer: signer(refusedWith: status), identifier: nil)
    }
    var information: CFDictionary?
    SecCodeCopySigningInformation(
      code, SecCSFlags(rawValue: kSecCSSigningInformation), &information)
    let fields = information as? [String: Any] ?? [:]
    let rights = fields[kSecCodeInfoEntitlementsDict as String] as? [String: Any] ?? [:]
    return CodeSignature(
      signer: signer(of: code, fields),
      identifier: fields[kSecCodeInfoIdentifier as String] as? String,
      canRunMachines: machineRights.contains { rights[$0] as? Bool == true })
  }

  private static func signer(of code: SecStaticCode, _ fields: [String: Any]) -> CodeSigner {
    // Only the program itself. What an application has beside it can be gigabytes, and leftovers
    // of an update in there are no reason for an alarm.
    let status = check(code, kSecCSDoNotValidateResources)
    guard status == errSecSuccess else { return signer(refusedWith: status) }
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

  /// It never waits for the network.
  private static func check(
    _ code: SecStaticCode, _ flags: UInt32, _ requirement: SecRequirement? = nil
  ) -> OSStatus {
    SecStaticCodeCheckValidity(
      code, SecCSFlags(rawValue: flags).union(.noNetworkAccess), requirement)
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
