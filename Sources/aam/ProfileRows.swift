import AAMCore
import Foundation

// The shape of everything `aam` tells about one process. The path of its program is in there and
// nothing else of how it was started: a command line can hold a password.

/// Whom a process belongs to.
struct OwnerRow: Encodable {
  /// `session`, `engine`, `project`, `application`, `backgroundItem`, `macOS`, `otherUser`, or
  /// `unknown`.
  let kind: String
  /// Left out for `unknown`.
  let name: String?

  init(_ belonging: Belonging) {
    kind = belonging.kind
    name = belonging == .unknown ? nil : belonging.label
  }
}

/// One process with everything there is to say about it. A key that is left out is something
/// nobody knows, or something the process does not have.
struct ProfileRow: Encodable {
  struct Port: Encodable {
    let port: UInt16
    let reach: String
    /// How many are connected. Left out when nobody can tell.
    let clients: Int?
  }

  struct Peers: Encodable {
    struct Peer: Encodable {
      let pid: Int32
      let name: String?
    }

    let processes: [Peer]
    /// Connections that lead away from this Mac.
    let outsideThisMac: Int
    /// Connections on this Mac of which nobody can tell whom they are with.
    let unknown: Int
  }

  struct Signer: Encodable {
    /// `apple`, `developer`, `localOnly`, `unsigned`, `invalid`, or `unreadable`.
    let kind: String
    /// Only for a developer.
    let name: String?
    let team: String?
  }

  struct BackgroundItem: Encodable {
    let label: String
    let file: String
  }

  struct Odd: Encodable {
    let kind: String
    let explanation: String
  }

  struct Command: Encodable {
    let program: String
    let belongsTo: OwnerRow
    let startedAt: Date
  }

  let pid: Int32
  let parentPID: Int32
  let startedAt: Date
  /// The name alone when nothing else is known, as with a zombie.
  let executablePath: String
  /// The name a person knows the program by.
  let name: String
  let part: String?
  /// What it is for. Left out when nothing is known about the program.
  let summary: String?
  let belongsTo: OwnerRow
  let startedBy: [String]
  /// In percent of one core, with what its finished children used. Left out, like the next three,
  /// when nobody can tell, as with a process of another user while `ps` gives no answer.
  let cpuPercent: Double?
  /// The part of it that its finished children used.
  let finishedChildrenCpuPercent: Double?
  let memoryBytes: UInt64?
  let residentBytes: UInt64?
  /// What it held once it had settled. Only for a process that has grown a lot since.
  let memoryGrewFromBytes: UInt64?
  let memoryGrewSince: Date?
  /// Left out, like the next one, when nobody can tell, as with a process of another user.
  let readPerSecond: Int?
  let writtenPerSecond: Int?
  /// `busy`, `idle`, or `notWatched` when nobody can tell.
  let activity: String
  let idleSince: Date?
  /// Whether it was seen to work then. Otherwise it may have been idle for longer.
  let idleSinceIsExact: Bool?
  /// Left out when nobody can tell whether it has any.
  let ports: [Port]?
  /// Left out when nobody can tell.
  let connectedTo: Peers?
  /// `canGo`, `yourCall`, `inUse`, `comesBack`, or `leaveIt`.
  let verdict: String
  let reason: String
  /// What is gone when it ends.
  let lost: String?
  /// What takes care of it better than ending it does.
  let command: String?
  /// Left out where the file was not read.
  let signedBy: Signer?
  let backgroundItem: BackgroundItem?
  let isSlowed: Bool
  let isKept: Bool
  /// Without `signedBy`, what is odd about the signature is not in here.
  let oddities: [Odd]
  /// What uses the virtual machine right now, when it is one.
  let commands: [Command]

  /// - Parameter names: What every process of the same look is called.
  init(_ profile: ProcessProfile, names: [Int32: String]) {
    let process = profile.process
    pid = process.pid
    parentPID = process.parentPID
    startedAt = process.startedAt
    executablePath = process.executablePath
    name = profile.program.name
    part = profile.program.part
    summary = profile.summary
    belongsTo = OwnerRow(profile.belonging)
    startedBy = profile.startedBy
    let isMeasured = process.isMeasured
    cpuPercent = isMeasured ? tenths(profile.usage.cpuPercent) : nil
    finishedChildrenCpuPercent = isMeasured ? tenths(profile.usage.collectedPercent) : nil
    memoryBytes = isMeasured ? process.memoryBytes : nil
    residentBytes = isMeasured ? process.residentBytes : nil
    memoryGrewFromBytes = profile.growth?.from
    memoryGrewSince = profile.growth?.since
    readPerSecond = process.disk.map { _ in whole(profile.usage.readPerSecond) }
    writtenPerSecond = process.disk.map { _ in whole(profile.usage.writtenPerSecond) }
    activity =
      switch profile.idle {
      case .busy: "busy"
      case .idle: "idle"
      case .notWatched: "notWatched"
      }
    idleSince = profile.idle.idleSince?.date
    idleSinceIsExact = profile.idle.idleSince?.isExact
    ports =
      profile.ports.isEmpty && !profile.knowsSockets
      ? nil
      : profile.ports.map { Port(port: $0.port, reach: $0.reach.key, clients: $0.clients) }
    connectedTo = profile.peers.map { peers in
      Peers(
        processes: peers.pids.sorted().map { Peers.Peer(pid: $0, name: names[$0]) },
        outsideThisMac: peers.outsideThisMac, unknown: peers.unknown)
    }
    verdict = profile.verdict.kind.rawValue
    reason = profile.verdict.reason
    lost = profile.verdict.lost
    command = profile.verdict.command
    signedBy = profile.signature.map { Signer($0.signer) }
    backgroundItem = profile.launchItem.map { BackgroundItem(label: $0.label, file: $0.file) }
    isSlowed = profile.isSlowed
    isKept = profile.isKept
    oddities = profile.oddities.map { Odd(kind: $0.kind.rawValue, explanation: $0.explanation) }
    commands = profile.commands.map {
      Command(
        program: [$0.program.name, $0.program.part].compactMap(\.self).joined(separator: " "),
        belongsTo: OwnerRow($0.belonging), startedAt: $0.since)
    }
  }

  /// What the processes of a look are called, by their identifiers.
  static func names(of profiles: [ProcessProfile]) -> [Int32: String] {
    Dictionary(
      profiles.map { ($0.process.pid, $0.program.name) }, uniquingKeysWith: { first, _ in first })
  }
}

extension ProfileRow.Signer {
  init(_ signer: CodeSigner) {
    switch signer {
    case .apple: self.init(kind: "apple", name: nil, team: nil)
    case .developer(let name, let team): self.init(kind: "developer", name: name, team: team)
    case .localOnly: self.init(kind: "localOnly", name: nil, team: nil)
    case .unsigned: self.init(kind: "unsigned", name: nil, team: nil)
    case .invalid: self.init(kind: "invalid", name: nil, team: nil)
    case .unreadable: self.init(kind: "unreadable", name: nil, team: nil)
    }
  }
}

extension Reach {
  /// What it is called in JSON.
  var key: String {
    switch self {
    case .thisMac: "thisMac"
    case .network: "network"
    }
  }
}

extension IdleTime {
  /// Since when it has done nothing. Nil while it works, and when nobody can tell.
  var idleSince: (date: Date, isExact: Bool)? {
    guard case .idle(let since, let exactly) = self else { return nil }
    return (since, exactly)
  }
}

/// A number with one decimal, which is as exact as a measurement of a second is.
func tenths(_ number: Double) -> Double {
  number.isFinite ? (number * 10).rounded() / 10 : 0
}

/// Bytes a second. A part of one says nothing.
func whole(_ number: Double) -> Int {
  Int(exactly: number.rounded()) ?? 0
}
