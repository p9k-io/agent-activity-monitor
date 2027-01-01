import AAMCore
import Foundation
import Testing

/// What a person has to switch on before the app cleans up anything without asking.
struct CleanupRulesTests {
  @Test func `nothing is cleaned up until a person switches a rule on`() {
    let rules = CleanupRules()

    #expect(rules.enabled.isEmpty)
    #expect(rules.leftoversAfter == .seconds(30 * 60))
    #expect(rules.devServersAfter == .seconds(8 * 3600))
  }

  @Test func `rules are written with their times in seconds`() throws {
    let rules = CleanupRules(
      enabled: [.leftovers], leftoversAfter: .seconds(600), devServersAfter: .seconds(3600))

    let written = try JSONEncoder().encode(rules)

    #expect(
      String(data: written, encoding: .utf8)?.contains(#""leftoversAfter":600"#) == true)
    #expect(try JSONDecoder().decode(CleanupRules.self, from: written) == rules)
  }

  @Test func `what another version did not write has its default`() throws {
    let read = try JSONDecoder().decode(
      CleanupRules.self, from: Data(#"{"leftoversAfter": 60, "somethingNew": true}"#.utf8))

    #expect(read == CleanupRules(leftoversAfter: .seconds(60)))
  }

  /// Switched on by halves, a rule would do something else than what was agreed to.
  @Test func `a rule this version does not know switches nothing on`() {
    let written = Data(#"{"enabled": ["leftovers", "everything"]}"#.utf8)

    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(CleanupRules.self, from: written)
    }
  }
}
