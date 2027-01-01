import AAMCore
import Foundation
import Testing

/// What the section Cleanup says about the Cleanups there were.
struct CleanupJournalTests {
  typealias Moments = MomentWordingTests

  static let gigabyte: UInt64 = 1 << 30

  static func record(
    _ cause: CleanupRecord.Cause = .person, at date: Date = epoch, things: Int = 3,
    programs: [String] = ["node", "esbuild"], ended: Int = 7, byForce: Int = 0,
    survived: Int = 0, refused: Int = 0, megabytes: UInt64 = 412
  ) -> CleanupRecord {
    CleanupRecord(
      id: "x", at: date, cause: cause, things: things, programs: programs,
      outcome: .init(ended: ended, endedByForce: byForce, survived: survived, refused: refused),
      heldBytes: megabytes << 20, usedBefore: nil, usedAfter: nil)
  }

  // MARK: The last seven days

  @Test func `the header says what the last days came to, as memory that was cleaned up`() {
    let total = CleanupTotal(cleanups: 23, heldBytes: 14 * Self.gigabyte)

    #expect(
      total.headline
        == "\(Format.memory(14 * Self.gigabyte)) of memory cleaned up in the last 7 days")
    #expect(
      CleanupTotal(cleanups: 0, heldBytes: 0).headline == "Nothing cleaned up in the last 7 days")
  }

  @Test(arguments: [
    (23, "23 Cleanups. The last one today at 8:12: 3 leftovers, "),
    (1, "1 Cleanup, today at 8:12: 3 leftovers, "),
    // There was one, but that was before.
    (0, "The last one today at 8:12: 3 leftovers, "),
  ])
  func `below it stands how many there were, and what the last one was`(
    count: Int, beginning: String
  ) throws {
    let last = Self.record(.rule(.leftovers), at: try Moments.moment(28, 12, 8, 12))

    let text = CleanupTotal(cleanups: count, heldBytes: Self.gigabyte).detail(
      last: last, now: try Moments.moment(28, 12, 13), calendar: Moments.calendar(),
      locale: Moments.british)

    #expect(text == beginning + Format.memory(412 << 20) + ".")
    // Overview says the same about it.
    #expect(
      last.text(
        now: try Moments.moment(28, 12, 13), calendar: Moments.calendar(),
        locale: Moments.british)
        == "Cleaned up today at 8:12: 3 leftovers, " + Format.memory(412 << 20))
  }

  @Test func `without any Cleanup there is nothing to say about the last one`() {
    #expect(CleanupTotal(cleanups: 0, heldBytes: 0).detail(last: nil, now: epoch) == nil)
  }

  // MARK: Rows

  @Test(arguments: [
    (28, "Today 8:12", "Today 8:12 AM"), (27, "Yesterday 8:12", "Yesterday 8:12 AM"),
    (21, "21 Dec 8:12", "21 Dec 8:12 AM"),
  ])
  func `an entry says when it was, with the clock of the region`(
    day: Int, british: String, american: String
  ) throws {
    let record = Self.record(at: try Moments.moment(day, 12, 8, 12))
    func text(_ locale: Locale) throws -> String {
      record.momentText(
        now: try Moments.moment(28, 12, 13), calendar: Moments.calendar(), locale: locale)
    }

    #expect(try text(Moments.british) == british)
    // The clock of the system puts a space of its own before the letters.
    #expect(try text(Moments.american).replacing("\u{202f}", with: " ") == american)
  }

  @Test(arguments: [
    (CleanupRecord.Cause.person, "You"), (.rule(.leftovers), "Rule: leftovers"),
    (.rule(.idleDevServers), "Rule: dev servers"), (.request("1a2b3c4d"), "Request 1a2b3c4d"),
  ])
  func `an entry says who has decided it`(cause: CleanupRecord.Cause, text: String) {
    #expect(cause.text == text)
  }

  @Test(arguments: [
    (["vite"], "vite"), (["node", "esbuild", "vite"], "node, esbuild, vite"),
    (["Claude Code", "node", "vite", "esbuild"], "Claude Code, node and 2 more"),
    ([], "–"),
  ])
  func `an entry names a few programs and counts the others`(programs: [String], text: String) {
    #expect(Self.record(programs: programs).programsText == text)
  }

  @Test(arguments: [
    (CleanupRecord.Cause.rule(.leftovers), 3, 7, "3 leftovers, 7 processes"),
    (.rule(.idleDevServers), 1, 1, "1 dev server, 1 process"),
    (.person, 2, 5, "2 things, 5 processes"),
    // Something of each of them still runs, so only processes have gone.
    (.request("1a2b3c4d"), 0, 5, "5 processes"),
    (.person, 0, 0, "Nothing ended"),
  ])
  func `an entry says how many things and processes have ended`(
    cause: CleanupRecord.Cause, things: Int, processes: Int, text: String
  ) {
    #expect(Self.record(cause, things: things, ended: processes).countsText == text)
  }

  @Test func `what was ended by force counts as well`() {
    #expect(Self.record(things: 1, ended: 5, byForce: 2).countsText == "1 thing, 7 processes")
  }

  @Test(arguments: [
    (0, 0, nil), (1, 0, "1 process was ended by force."),
    (2, 0, "2 processes were ended by force."), (0, 1, "1 process was still running."),
    (0, 3, "3 processes were still running."),
    (2, 1, "2 processes were ended by force, 1 was still running."),
    (1, 2, "1 process was ended by force, 2 were still running."),
  ])
  func `an entry tells what did not go as asked`(byForce: Int, survived: Int, text: String?) {
    #expect(Self.record(byForce: byForce, survived: survived, refused: 4).troubleText == text)
  }
}
