import AAMCore
import Foundation
import Testing

/// The Verdict and the dialog go by the same facts. Whatever the one holds against ending
/// something, the other tells a person before they say yes, and it holds nothing against what can
/// go. So this goes through every case the Verdict was tested with.
struct DialogAgreesWithVerdictTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests
  typealias Case = VerdictRulesTests.Case

  static let cases =
    Rules.untouchable + Rules.keptAndStale + Rules.objections + Rules.returning + Rules.staying
    + Rules.severalObjections + Rules.startedAgain + Rules.engines + Rules.inSessions + Rules.others
    + VerdictOfFindingsTests.whole

  static func cases(_ kind: Verdict.Kind) -> [Case] { cases.filter { $0.kind == kind } }

  /// Cautions that a person should know and that speak against nothing.
  static let harmless = [
    "application:", "mayContinue:", "onlyWindow:", "stubborn", "comesBack", "pages", "nowhere",
    "notAsking:", "notStale:",
  ]

  func objections(_ proposal: CleanupProposal) -> [String] {
    proposal.keys.filter { key in !Self.harmless.contains(where: key.hasPrefix) }
  }

  /// The dialog for each finding a process is in.
  func dialogs(_ row: Case) throws -> [CleanupProposal] {
    try row.scene.findings.filter { finding in
      finding.processes.contains { $0.pid == row.pid }
    }.map { try #require(row.scene.proposal(for: .findings([FindingReference($0)]))) }
  }

  @Test(arguments: cases(.canGo))
  func `nothing speaks against what can go`(row: Case) throws {
    let dialogs = try dialogs(row)

    #expect(!dialogs.isEmpty)
    for dialog in dialogs {
      #expect(objections(dialog) == [])
      // For what is not Stale that is no objection.
      #expect(!dialog.keys.contains("comesBack"))
      #expect(dialog.canProceed)
    }
  }

  @Test(arguments: cases(.canGo))
  func `nor against all that can go together`(row: Case) throws {
    let profiler = row.scene.profiler
    let free = row.scene.findings.filter { finding in
      finding.processes.allSatisfy { profiler.profile(of: $0.pid)?.verdict.kind == .canGo }
    }

    let dialog = try #require(
      row.scene.proposal(for: .findings(free.map(FindingReference.init))))

    #expect(objections(dialog) == [])
  }

  /// What the Verdict says of each objection, and the caution that tells the same.
  static let told: [(words: String, key: String)] = [
    ("You chose to keep it", "kept:"),
    ("it is still working", "busy:"),
    ("it worked", "recent:"),
    ("connected to it", "client:"),
    ("waiting for your answer", "waiting:"),
    ("running in the background", "background:"),
    ("it may show", "mayShow:"),
    ("A newer copy", "duplicate:"),
    ("runs a container", "containerCommand"),
    ("virtual machine", "containers"),
    ("it keeps this Mac awake", "awake"),
    ("Agent Activity Monitor runs in it", "app"),
    ("Example runs in it and would end too", "application:Example"),
    ("would end too", "alsoEnds:"),
    ("nobody can tell whether that still works", "foreign:"),
    ("a background item", "comesBack"),
    ("starts it again", "comesBack"),
    ("runs in it", "inside:"),
    ("run in it", "inside:"),
    ("has watched", "unwatched:"),
    ("macOS does not say who", "clientsUnknown"),
    ("macOS does not say whether it keeps", "awakeUnknown"),
    ("macOS does not say whether a virtual machine", "machinesUnknown"),
  ]

  static let refused = cases(.yourCall).filter { row in
    row.scene.findings.contains { $0.processes.contains { $0.pid == row.pid } }
  }

  @Test(arguments: refused)
  func `what speaks against something Stale is told in its dialog`(row: Case) throws {
    // The sentences that name nobody come first, because the others have words of theirs in them.
    let unknown = Self.told.suffix(3).first { row.reason.contains($0.words) }
    let expected = try #require(
      unknown ?? Self.told.first { row.reason.contains($0.words) }, "\(row.reason)")

    #expect(try dialogs(row).contains { $0.keys.contains { $0.hasPrefix(expected.key) } })
  }

  @Test func `every objection has a case`() {
    let reasons = Self.refused.map(\.reason)

    #expect(reasons.count > 40)
    for (words, _) in Self.told {
      #expect(reasons.contains { $0.contains(words) }, "\(words)")
    }
  }

  @Test(arguments: cases(.inUse))
  func `whoever ends what is in use is told who needs it`(row: Case) throws {
    #expect(try !objections(#require(row.scene.proposal(ending: row.pid))).isEmpty)
  }

  @Test(arguments: cases(.leaveIt))
  func `what must stay cannot be ended, whatever else is known about it`(row: Case) throws {
    let proposal = try #require(row.scene.proposal(ending: row.pid))

    #expect(!proposal.canProceed)
    #expect(proposal.message == row.reason)
  }
}
