/// Who vouches for a program with a signature.
public enum CodeSigner: Sendable, Equatable {
  /// Apple made it. Whether it is a part of macOS only its place tells: Apple also gives programs
  /// away that a person has to install, and signs some of them like any other developer.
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
  /// The file that was read. Nil when nobody could read it.
  public let file: FileStamp?

  public init(signer: CodeSigner, identifier: String?, file: FileStamp? = nil) {
    self.signer = signer
    self.identifier = identifier
    self.file = file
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
      let parts = certificate.wholeMatch(of: /(.+?): (.+?)( \([A-Z0-9]{10}\))?/)
      let name = parts.map { String($0.2) } ?? certificate
      // Apple checks who a Developer ID is made out to. On any other certificate stands what a
      // person calls themselves in their account, and that can be the name of Apple as well.
      let isFromApple =
        parts?.1 == "Developer ID Application"
        && (name == "Apple Inc." || name.hasPrefix("Apple Inc. - "))
      self = isFromApple ? .apple : .developer(name: name, team: team)
    }
  }
}
