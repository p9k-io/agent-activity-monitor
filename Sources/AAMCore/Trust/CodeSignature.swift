/// Who vouches for a program with a signature.
public enum CodeSigner: Sendable, Equatable {
  /// It came with macOS, or Apple made it.
  case apple
  /// Somebody Apple knows.
  case developer(name: String, team: String?)
  /// Whoever built it. Nobody vouches for who that was: a compiler signs everything like this, and
  /// anybody can make a certificate for themselves, with any name on it.
  case localOnly
  case unsigned
  /// The file is not what was signed. The status is the reason macOS gives.
  case invalid(status: Int32)
  /// The file is gone or may not be read, so nobody can tell.
  case unreadable
}

/// What the signature of a program says.
public struct CodeSignature: Sendable, Equatable {
  public let signer: CodeSigner
  /// What the program calls itself in it, for example `com.example.sync`. Anybody can sign with
  /// any identifier, so it is worth as much as the signer.
  public let identifier: String?
  /// Whether it asks to run virtual machines. macOS lets no program do that without asking for it
  /// here, whatever the program is called.
  public let canRunMachines: Bool

  public init(signer: CodeSigner, identifier: String?, canRunMachines: Bool = false) {
    self.signer = signer
    self.identifier = identifier
    self.canRunMachines = canRunMachines
  }
}

extension CodeSigner {
  /// Who a certificate that Apple vouches for was made out to. The App Store signs what it sells
  /// with a certificate of its own, so there the developer is known by the team alone.
  ///
  /// - Parameters:
  ///   - certificate: The name of the certificate, for example
  ///     `Developer ID Application: Example Inc. (ABCDE12345)`.
  ///   - identifier: What the program calls itself.
  public init(certificate: String, team: String?, identifier: String?) {
    if certificate.hasSuffix(" OS Application Signing") {
      // Nobody else gets a program into the App Store under a name of Apple.
      let isFromApple = identifier?.hasPrefix("com.apple.") == true
      self = isFromApple ? .apple : .developer(name: "App Store", team: team)
    } else {
      // What the certificate is for, then the name, then the number of the team or the person.
      let name = certificate.firstMatch(of: /: (.+?)( \([A-Z0-9]{10}\))?$/)?.1
      self = .developer(name: name.map(String.init) ?? certificate, team: team)
    }
  }
}
