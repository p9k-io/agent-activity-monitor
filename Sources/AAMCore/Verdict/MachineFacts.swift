/// What a look found out about the Mac besides its processes. Finding it out costs more, so not
/// every look asks for everything. What was not asked for, or was not answered, is nil and never
/// passes for "nobody" or "nothing".
public struct MachineFacts: Sendable, Equatable {
  public var inducedLoad: [InducedLoad]
  /// Who is connected with whom, among the processes of the current user.
  public var sockets: SocketTable?
  /// A look made for another section can reach Ports before it asks for its own look.
  package var awaitingListenerCheck = false
  package var unconfirmedListeners: Set<Int32> = []
  /// The ports of other users.
  public var foreign: [ForeignListener]?
  /// A failed reading cannot settle whether these sockets closed or changed hands.
  package var lastSeenListeners: [ForeignListener] = []
  /// Whether the answer to that is still to come. Until then it is the one from when somebody
  /// wanted to know them the last time, and nil when nobody did.
  public var isReadingForeign: Bool
  /// What launchd runs in the background.
  public var launch: LaunchState?
  /// Who signed the programs, by path, as far as they were read.
  public var signatures: [String: CodeSignature]
  /// Who keeps the Mac awake.
  public var keepAwake: Set<Int32>?
  /// Which processes of the current user macOS lets run virtual machines.
  public var mayRunMachines: Set<Int32>?
  /// What a person has slowed down.
  public var slowed: Set<ProcessRecord.Key>
  /// What a person has chosen to keep.
  public var kept: [Kept]
  public var oddities: [Oddity]

  public init(
    inducedLoad: [InducedLoad] = [], sockets: SocketTable? = nil,
    foreign: [ForeignListener]? = nil, isReadingForeign: Bool = false,
    launch: LaunchState? = nil, signatures: [String: CodeSignature] = [:],
    keepAwake: Set<Int32>? = nil, mayRunMachines: Set<Int32>? = nil,
    slowed: Set<ProcessRecord.Key> = [], kept: [Kept] = [], oddities: [Oddity] = []
  ) {
    self.inducedLoad = inducedLoad
    self.sockets = sockets
    self.foreign = foreign
    self.isReadingForeign = isReadingForeign
    self.launch = launch
    self.signatures = signatures
    self.keepAwake = keepAwake
    self.mayRunMachines = mayRunMachines
    self.slowed = slowed
    self.kept = kept
    self.oddities = oddities
  }
}
