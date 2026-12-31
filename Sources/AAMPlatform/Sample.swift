import AAMCore
import Foundation

/// What a look finds out besides what every look does. Each of these costs something, so whoever
/// shows nothing of it leaves it out.
public struct SampleDetail: OptionSet, Sendable {
  public let rawValue: Int

  public init(rawValue: Int) {
    self.rawValue = rawValue
  }

  /// What speaks against ending something and only macOS knows: who is connected with whom, who
  /// keeps the Mac awake, and who may run a virtual machine.
  public static let sockets = SampleDetail(rawValue: 1 << 0)
  /// The ports of other users.
  public static let foreignPorts = SampleDetail(rawValue: 1 << 1)
  /// What launchd runs, as it is now. Every look knows what it ran a while ago.
  public static let launchItems = SampleDetail(rawValue: 1 << 2)
  /// Who signed the programs.
  public static let signatures = SampleDetail(rawValue: 1 << 3)
  /// Everything there is to say about each process. It says more when the look asks for the
  /// others as well.
  public static let profiles = SampleDetail(rawValue: 1 << 4)
}

/// Everything one look of the Sampler or the Monitor found.
public struct Sample: Sendable {
  public let observation: Reading
  public let usage: Usage
  public let memory: Memory
  /// Everything that runs, as things a person knows. In no particular order.
  public let groups: [LoadGroup]
  public let culprits: [TrackedCulprit]
  public let findings: [StaleFinding]
  /// What the look found out about the Mac besides its processes.
  public let facts: MachineFacts
  /// Has learned about every process here. Whoever names one asks this, because it also knows who
  /// has started it.
  public let catalog: ProgramCatalog
  /// One for each process, from the oldest. Empty when nobody asked for them.
  public var profiles: [ProcessProfile]
  /// The findings that can go, as the app offers them to a person. It takes the sockets to tell.
  /// Nil when nobody asked for profiles.
  public var canGo: [StaleFinding]?
  /// What the whole Mac did since the look before. Nil on the first look, and when the system
  /// does not tell.
  public let machine: MachineLoad?
  /// What the whole Mac did in the last ten minutes, the oldest first and `machine` last.
  public let recent: [MachineLoad]
  /// CPU use of the whole Mac that none of the groups accounts for, in percent of one core. Like
  /// the two below, it is zero when nothing is known about the whole Mac.
  public let untracedCPU: Double
  /// The same for the memory that programs and the system hold, in bytes.
  public let untracedMemory: Double
  /// The same for the disk, in bytes read and written a second.
  public let untracedDisk: Double
  /// Nil when the Mac is not overloaded.
  public let overload: Overload?
  /// What the Cleanup rules a person has switched on may end, and what they leave. Only a Sampler
  /// looks for long enough to tell.
  public var cleanup = AutomaticCleanup.Judgement()
  /// An empty Keep list may also mean that the Store was absent or unreadable.
  /// Only the Sampler can confirm it read the list for this look.
  package var hasReadKept = false
  /// Whom the app has to give their full speed back right after this look, the oldest first. They
  /// were slowed down, or have inherited it. Only a Sampler tells.
  public var fullSpeed: [ProcessRecord.Key] = []

  public init(
    observation: Reading, usage: Usage, memory: Memory, groups: [LoadGroup],
    culprits: [TrackedCulprit], findings: [StaleFinding], facts: MachineFacts,
    catalog: ProgramCatalog = .standard, profiles: [ProcessProfile] = [], machine: MachineLoad?,
    recent: [MachineLoad], overload: Overload?
  ) {
    self.observation = observation
    self.usage = usage
    self.memory = memory
    self.groups = groups
    self.culprits = culprits
    self.findings = findings
    self.facts = facts
    self.catalog = catalog
    self.profiles = profiles
    self.machine = machine
    self.recent = recent
    self.overload = overload
    untracedCPU = machine?.untraced(.cpu, besides: groups) ?? 0
    untracedMemory = machine?.untraced(.memory, besides: groups) ?? 0
    untracedDisk = machine?.untraced(.disk, besides: groups) ?? 0
  }

  public var takenAt: Date { observation.snapshot.takenAt }

  /// Whether it has something to say about everything the main window shows. The first look of all
  /// has not: what anything uses takes two to tell.
  public var isComplete: Bool { canGo != nil && machine != nil }

  /// What a person may want to look at. `facts` tells the same about each process of a program,
  /// and here it is once.
  public var oddities: [Oddity] {
    var seen: Set<Oddity.ID> = []
    return facts.oddities.filter { seen.insert($0.id).inserted }
  }
}
