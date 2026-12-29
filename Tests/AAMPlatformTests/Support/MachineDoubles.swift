import AAMCore
import AAMPlatform
import Foundation
import Synchronization

/// Sockets as a test declares them, instead of asking the system. It notes who was asked about.
final class DeclaredSockets: SocketSource {
  private struct Asked {
    var tables: [[Int32]] = []
    var foreign: [Set<Int32>] = []
  }

  private let asked = Mutex(Asked())
  private let table: SocketTable
  private let foreign: Mutex<[ForeignListener]?>
  /// Nil when nobody has to wait for the ports of others.
  private let mayAnswer: DispatchSemaphore?

  /// - Parameter isSlow: Whether the ports of others are told only after `letAnswer()`, or after a
  ///   while, so that nobody who waits for them hangs.
  init(
    _ table: SocketTable = SocketTable(), foreign: [ForeignListener]? = nil, isSlow: Bool = false
  ) {
    self.table = table
    self.foreign = Mutex(foreign)
    mayAnswer = isSlow ? DispatchSemaphore(value: 0) : nil
  }

  /// Has others hold these ports from now on.
  func change(foreign ports: [ForeignListener]?) { foreign.withLock { $0 = ports } }

  func letAnswer() { mayAnswer?.signal() }

  /// The processes of each question about sockets.
  var tables: [[Int32]] { asked.withLock { $0.tables } }
  /// The processes that were left out of each question about the ports of others.
  var foreignQuestions: [Set<Int32>] { asked.withLock { $0.foreign } }

  func table(of pids: [Int32]) -> SocketTable {
    asked.withLock { $0.tables.append(pids) }
    return table
  }

  func foreignListeners(besides pids: Set<Int32>) -> [ForeignListener]? {
    asked.withLock { $0.foreign.append(pids) }
    _ = mayAnswer?.wait(timeout: .now() + 3)
    return foreign.withLock { $0 }
  }
}

/// Who keeps the Mac awake, as a test declares it. Nil is what macOS does not say.
struct DeclaredStillness: StillnessSource {
  var keepAwake: Set<Int32>?

  func signs(of pids: [Int32]) -> StillnessSigns? {
    keepAwake.map { StillnessSigns(keepAwake: $0) }
  }
}

/// Which programs may run virtual machines, as a test declares it. It notes who was asked about.
final class DeclaredMachineRights: MachineRightsSource {
  private let programs: Set<String>
  private let asked = Mutex<[[Int32]]>([])

  init(_ programs: Set<String> = []) {
    self.programs = programs
  }

  /// The processes of each question.
  var questions: [[Int32]] { asked.withLock { $0 } }

  func holders(among processes: [ProcessRecord]) -> Set<Int32> {
    asked.withLock { $0.append(processes.map(\.pid)) }
    return Set(processes.filter { programs.contains($0.executablePath) }.map(\.pid))
  }
}

/// Who signed which program, as a test declares it. All others are signed by whoever built them. It
/// is known only after the file was read.
final class DeclaredSignatures: SignatureSource {
  static let signature = CodeSignature(signer: .localOnly, identifier: "example")

  private struct Files {
    var read: [String] = []
    var known: Set<String> = []
    var timesAsked = 0
  }

  private let declared: [String: CodeSignature]
  private let files = Mutex(Files())

  init(_ declared: [String: CodeSignature] = [:]) {
    self.declared = declared
  }

  /// The files that were read, in that order.
  var read: [String] { files.withLock { $0.read } }
  /// How often somebody wanted to know what is known already.
  var timesAsked: Int { files.withLock { $0.timesAsked } }

  /// Puts another file in the place of one that was read.
  func replace(_ path: String) {
    files.withLock { _ = $0.known.remove(path) }
  }

  func known(_ path: String) -> CodeSignature? {
    files.withLock { files in
      files.timesAsked += 1
      return files.known.contains(path) ? signature(of: path) : nil
    }
  }

  func read(_ path: String) -> CodeSignature {
    files.withLock { files in
      files.read.append(path)
      files.known.insert(path)
    }
    return signature(of: path)
  }

  private func signature(of path: String) -> CodeSignature { declared[path] ?? Self.signature }
}

/// A launchd that hangs until a test lets it answer. It gives up after a while, so that nobody who
/// waits for it hangs as well.
final class HangingLaunchItems: LaunchItemSource {
  private let mayAnswer = DispatchSemaphore(value: 0)
  private let answer: LaunchState
  private let asked = Mutex(0)

  init(_ answer: LaunchState) {
    self.answer = answer
  }

  var timesAsked: Int { asked.withLock { $0 } }

  func state() -> LaunchState? {
    asked.withLock { $0 += 1 }
    _ = mayAnswer.wait(timeout: .now() + 3)
    return answer
  }

  func letAnswer() { mayAnswer.signal() }
}
