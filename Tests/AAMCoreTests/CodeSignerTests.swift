import AAMCore
import Testing

struct CodeSignerTests {
  func signer(_ certificate: String, identifier: String? = "com.example.sync") -> CodeSigner {
    CodeSigner(certificate: certificate, team: "ABCDE12345", identifier: identifier)
  }

  @Test(arguments: [
    ("Developer ID Application: Example, Inc. (ABCDE12345)", "Example, Inc."),
    ("Apple Development: Alex Example (PQRST67890)", "Alex Example"),
    ("3rd Party Mac Developer Application: Example (ABCDE12345)", "Example"),
    // Only the last brackets hold the number of the team, and only when there is one.
    ("Developer ID Application: Example (Europe) Ltd. (ABCDE12345)", "Example (Europe) Ltd."),
    ("Developer ID Application: Example (Europe)", "Example (Europe)"),
    ("Developer ID Application: Example: Tools (ABCDE12345)", "Example: Tools"),
    ("Developer ID Application: Example", "Example"),
    // Made out to nobody in particular.
    ("TestFlight Beta Distribution", "TestFlight Beta Distribution"),
  ])
  func `a developer goes by the name on the certificate`(certificate: String, name: String) {
    #expect(signer(certificate) == .developer(name: name, team: "ABCDE12345"))
  }

  @Test(arguments: ["Apple Mac OS Application Signing", "Apple iPhone OS Application Signing"])
  func `the App Store signs in place of the developer`(certificate: String) {
    #expect(signer(certificate) == .developer(name: "App Store", team: "ABCDE12345"))
    #expect(
      signer(certificate, identifier: nil) == .developer(name: "App Store", team: "ABCDE12345"))
  }

  @Test func `what Apple itself has in the App Store is from Apple`() {
    #expect(
      signer("Apple Mac OS Application Signing", identifier: "com.apple.example") == .apple)
  }

  /// Such as `container`, which Apple gives away on GitHub.
  @Test(arguments: [
    "Developer ID Application: Apple Inc. - Containerization (UPBK2H6LZM)",
    "Developer ID Application: Apple Inc. (ABCDE12345)", "Developer ID Application: Apple Inc.",
  ])
  func `what Apple signs like any other developer is from Apple as well`(certificate: String) {
    #expect(signer(certificate) == .apple)
    #expect(signer(certificate, identifier: nil) == .apple)
  }

  /// Apple checks only who a Developer ID is made out to. The name on any other certificate is what
  /// a person calls themselves.
  @Test(arguments: [
    ("Apple Development: Apple Inc. (PQRST67890)", "Apple Inc."),
    ("Mac Developer: Apple Inc. - Containerization (PQRST67890)", "Apple Inc. - Containerization"),
    ("Apple Distribution: Apple Inc. (ABCDE12345)", "Apple Inc."),
    ("3rd Party Mac Developer Application: Apple Inc. (ABCDE12345)", "Apple Inc."),
    (
      "Apple Development: Developer ID Application: Apple Inc. (PQRST67890)",
      "Developer ID Application: Apple Inc."
    ),
    // Somebody else, whose name only looks like it.
    ("Developer ID Application: Apple Inc (ABCDE12345)", "Apple Inc"),
    ("Developer ID Application: Apple Inc.x (ABCDE12345)", "Apple Inc.x"),
    ("Developer ID Application: Apple Inc. Example (ABCDE12345)", "Apple Inc. Example"),
    ("Developer ID Application: Apple Inc.- Example (ABCDE12345)", "Apple Inc.- Example"),
    ("Developer ID Application: Apple Incorporated (ABCDE12345)", "Apple Incorporated"),
    ("Developer ID Application: Example Apple Inc. (ABCDE12345)", "Example Apple Inc."),
    ("Developer ID Application: apple inc. (ABCDE12345)", "apple inc."),
    ("Apple Inc.", "Apple Inc."),
  ])
  func `whoever is only called like Apple stays a developer`(certificate: String, name: String) {
    #expect(signer(certificate) == .developer(name: name, team: "ABCDE12345"))
    #expect(
      signer(certificate, identifier: "com.apple.example")
        == .developer(name: name, team: "ABCDE12345"))
  }

  @Test func `a developer who takes a name of Apple stays a developer`() {
    #expect(
      signer("Developer ID Application: Example (ABCDE12345)", identifier: "com.apple.example")
        == .developer(name: "Example", team: "ABCDE12345"))
  }
}
