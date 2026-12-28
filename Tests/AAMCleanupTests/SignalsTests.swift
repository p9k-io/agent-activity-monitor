import AAMCore
import AAMPlatform
import Darwin
import Foundation
import Synchronization
import Testing

@testable import AAMCleanup

/// Remembers the signals that would leave, and sends none.
final class SignalLog: Sendable {
  struct Entry: Equatable {
    let pid: Int32
    let signal: Int32
  }

  private let entries = Mutex<[Entry]>([])

  var sent: [Entry] { entries.withLock(\.self) }

  /// - Parameter alsoSending: Whether a helper gets them after all, once they are written down.
  func signals(alsoSending: Bool = false) -> Signals {
    Signals { pid, signal in
      self.entries.withLock { $0.append(Entry(pid: pid, signal: signal)) }
      return alsoSending ? Helper.signal(pid, signal) : 0
    }
  }
}

struct SignalsTests {
  let log = SignalLog()

  /// To the system these are not single processes: 0 and what is below it are whole groups, and
  /// -1 is everything there is.
  @Test func `a signal never leaves for the first process, for a group or for everybody`() throws {
    let first = try #require(KernelProcessTable.process(1))
    let mine = try #require(KernelProcessTable.process(getpid()))
    let signals = log.signals()

    for pid in [first.pid, 0, -1, -mine.groupID, -mine.pid, .min] {
      for start in [first.startedAt, mine.startedAt] {
        #expect(!signals.send(SIGTERM, to: ProcessRecord.Key(pid: pid, startedAt: start)))
      }
    }

    #expect(log.sent.isEmpty)
  }

  @Test func `a signal leaves only for the process that was meant`() throws {
    let helper = try Helper.start("sleep")
    defer { helper.process.terminate() }
    let key = try #require(helper.key)
    let signals = log.signals()

    #expect(signals.send(SIGTERM, to: key))
    // Somebody else had the number before.
    let former = ProcessRecord.Key(pid: key.pid, startedAt: key.startedAt.addingTimeInterval(-60))
    #expect(!signals.send(SIGTERM, to: former))

    #expect(log.sent == [SignalLog.Entry(pid: helper.pid, signal: SIGTERM)])
  }

  @Test func `what has ended gets no signal any more`() async throws {
    let helper = try Helper.start("sleep")
    let key = try #require(helper.key)
    helper.process.terminate()
    await helper.exit()

    #expect(!log.signals().send(SIGTERM, to: key))
    #expect(log.sent.isEmpty)
  }
}
