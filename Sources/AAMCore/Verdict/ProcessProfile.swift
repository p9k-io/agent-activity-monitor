import Foundation

/// Everything there is to say about one process, in the words the app, the command line tool and
/// the MCP server all use.
public struct ProcessProfile: Sendable, Equatable, Identifiable {
  public let process: ProcessRecord
  public let program: Program
  public let note: ProgramNote?
  /// What the program is for, as one sentence. Nil when nothing says so.
  public let summary: String?
  public let kind: ProcessKind
  public let belonging: Belonging
  /// Why it is attributed where it is. Nil for what no Session and no Project has to do with.
  public let evidence: Evidence?
  /// The names of what started it, and of what started that, the nearest first.
  public let startedBy: [String]
  public let usage: ProcessUsage
  public let idle: IdleTime
  public let growth: MemoryGrowth?
  /// The ports it waits for connections on.
  public let ports: [PortUse]
  /// Whom it is connected with. Nil when nobody asked, and for the process of another user.
  public let peers: Peers?
  public let verdict: Verdict
  /// Who signed its program. Nil until the file was read, which whoever shows one process alone
  /// does for that one.
  public var signature: CodeSignature?
  /// The background item launchd runs it for.
  public let launchItem: LaunchItem?
  /// Whether a person has slowed it down.
  public let isSlowed: Bool
  /// Whether a person has chosen to keep it.
  public let isKept: Bool
  public let oddities: [Oddity]
  /// What uses the virtual machine right now, when it is one.
  public let commands: [ContainerCommand]

  public var id: ProcessRecord.Key { process.key }

  /// Whether a virtual machine runs in the process itself.
  var isMachine: Bool { VirtualMachineProgram(process)?.role == .machine }

  /// What of its memory is still there although it does not hold it: shared with others, or freed and
  /// not taken back yet.
  ///
  /// What both a virtual machine and the program around it have written is resident twice, so that
  /// much says nothing. The rest is memory of the machine that the program does not count as its own.
  var bytesNotHeld: UInt64 {
    let told = process.memoryBytes * (isMachine ? 2 : 1)
    return process.residentBytes > told ? process.residentBytes - told : 0
  }
}

/// A command on this Mac that uses a virtual machine of containers right now. From outside nobody
/// can tell apart what works in there, so this is the best hint there is.
public struct ContainerCommand: Sendable, Equatable {
  public let program: Program
  public let belonging: Belonging
  public let since: Date

  public init(program: Program, belonging: Belonging, since: Date) {
    self.program = program
    self.belonging = belonging
    self.since = since
  }
}
