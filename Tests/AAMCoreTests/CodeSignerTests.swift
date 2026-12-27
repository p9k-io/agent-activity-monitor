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

  @Test func `a developer who takes a name of Apple stays a developer`() {
    #expect(
      signer("Developer ID Application: Example (ABCDE12345)", identifier: "com.apple.example")
        == .developer(name: "Example", team: "ABCDE12345"))
  }
}
