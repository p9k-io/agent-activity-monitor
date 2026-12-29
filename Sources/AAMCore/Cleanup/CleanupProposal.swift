import Foundation

/// What a person is asked to confirm before a Cleanup: what would be ended, what would be left
/// alone, and what they should know before saying yes.
public struct CleanupProposal: Sendable, Equatable, Identifiable {
  /// How the Cleanup is carried out once it is confirmed.
  public enum Means: Sendable, Equatable {
    /// The processes are asked to exit, and what does not exit is ended by force. An application
    /// is only asked.
    case endProcesses
    /// The simulator with this device identifier is shut down by Xcode's own tool.
    case shutDownSimulator(device: String)
  }

  /// One process the Cleanup would end, with where it belongs.
  public struct Target: Sendable, Equatable, Identifiable {
    public let process: ProcessRecord
    public let program: Program
    /// Nil for a process that belongs to no Project.
    public let kind: ProcessKind?
    /// The Session the process is attributed to.
    public let session: Session?

    public var id: ProcessRecord.Key { process.key }

    /// What to call the process: `vite`, `OpenCode · server`. The window of a Session goes by its
    /// Harness, also when its file is called something nobody knows.
    public var name: String {
      guard kind == .harness, let harness = session?.id.harness.label, program.name != harness
      else { return program.label }
      return harness
    }
  }

  /// How to reopen a Session the Cleanup would end, or that may end because of it.
  public struct Resume: Sendable, Equatable, Identifiable {
    public let session: SessionID
    public let title: String
    public let command: String
    /// The windows it has now. As long as one of them is open there is nothing to reopen.
    let windows: [ProcessRecord.Key]

    public init(
      session: SessionID, title: String, command: String, windows: [ProcessRecord.Key]
    ) {
      self.session = session
      self.title = title
      self.command = command
      self.windows = windows
    }

    public var id: SessionID { session }
  }

  /// How long a process that is asked to exit has for it before it is ended by force.
  public static let patience = Duration.seconds(5)

  public let id: String
  /// What is proposed, as a question.
  public let title: String
  /// What it is about, in a sentence or two.
  public let message: String
  /// What a person must know before saying yes.
  public let cautions: [Caution]
  /// What the app has called Stale by the time a person sees this. When it is not so any more, they
  /// have to be told, whatever they had asked for.
  let calledStale: Set<ProcessRecord.Key>
  public let means: Means
  /// The processes asked for. What they started is ended with them.
  public let asked: [ProcessRecord.Key]
  /// Everything that would be gone, each process before the processes it started.
  public let ending: [Target]
  /// The same as a person would count it: the processes of each finding, Session or tree they chose.
  /// One process can belong to two of them.
  public let things: [Set<ProcessRecord.Key>]
  /// What of it gets a signal, in the same order.
  public let targets: [Target]
  /// The main processes of the applications among it. They are asked to quit, and never forced.
  public let applications: [ProcessRecord.Key]
  /// Those of them that stop containers before they quit, which can take a while.
  public let stoppingContainers: Set<ProcessRecord.Key>
  /// What these applications have started. It ends with them and gets no signal.
  public let leftToApplications: [ProcessRecord]
  /// The targets that may ignore the request to exit.
  public let stubborn: Set<ProcessRecord.Key>
  /// What a Session that ends has started and what goes on without it.
  public let staysRunning: [ProcessRecord]
  /// What was asked for and is left alone, with the reason.
  public let refused: [CleanupPlan.Refusal]
  public let resume: [Resume]
  /// The command that stops a virtual machine in order. Ending it does not.
  public let command: String?
  /// The Cleanup request the proposal answers, when it answers one.
  public let request: CleanupRequest?
  /// When the look was taken the proposal was made from.
  public let takenAt: Date

  /// What the cautions say, each sentence once: several of them can say the same.
  public var sentences: [String] {
    var given: Set<String> = []
    return cautions.map(\.text).filter { given.insert($0).inserted }
  }

  /// The memory of everything that would end.
  public var memoryBytes: UInt64 {
    ending.reduce(0) { $0 + $1.process.memoryBytes }
  }

  /// False when nothing is left to end.
  public var canProceed: Bool { !targets.isEmpty || !applications.isEmpty }
}
