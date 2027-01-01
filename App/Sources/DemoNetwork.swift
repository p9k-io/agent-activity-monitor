#if DEBUG
  import AAMCore
  import Foundation

  /// Which ports are taken on the made-up Mac, and who is connected with whom.
  nonisolated struct DemoNetwork: Sendable {
    /// A connection, by who opened it and to what.
    struct Client: Sendable {
      /// Nil for somebody outside of the made-up Mac.
      let from: Int32?
      let to: Int32?
      let port: UInt16
    }

    /// A pipe from one program to another.
    struct Pipe: Sendable {
      let from: Int32
      let to: Int32
      /// Whether the reader was started to read it as its input.
      var isInput = false
    }

    var listeners: [Listener] = []
    var datagramPorts: [DatagramPort] = []
    var clients: [Client] = []
    /// Connections through Unix sockets.
    var links: [(from: Int32, to: Int32)] = []
    var pipes: [Pipe] = []
    /// Those whose sockets macOS does not tell.
    var unreadable: Set<Int32> = []
    /// The ports of other users. Nil when they cannot be told.
    var foreign: [ForeignListener]? = []

    mutating func add(_ other: DemoNetwork) {
      listeners += other.listeners
      datagramPorts += other.datagramPorts
      clients += other.clients
      links += other.links
      pipes += other.pipes
      unreadable.formUnion(other.unreadable)
      if let others = other.foreign { foreign?.append(contentsOf: others) }
    }

    // MARK: Writing it down

    /// - Parameter reach: From where somebody can connect to it.
    mutating func listen(_ pid: Int32, on port: UInt16, _ reach: Reach = .thisMac) {
      listeners.append(Listener(pid: pid, port: port, reach: reach))
    }

    mutating func connect(_ clients: Int32?..., to server: Int32, on port: UInt16) {
      self.clients += clients.map { Client(from: $0, to: server, port: port) }
    }

    /// Whoever talks to a server on the internet.
    mutating func connectOutside(_ pids: Int32...) {
      clients += pids.map { Client(from: $0, to: nil, port: 443) }
    }

    // MARK: What a look finds

    func table(of pids: Set<Int32>) -> SocketTable {
      var connections: [Connection] = []
      for (index, client) in clients.enumerated() {
        // macOS gives each connection a number of its own at the end that opened it.
        let own = UInt16(50_000 + index)
        let isOnThisMac = client.from != nil && client.to != nil
        if let pid = client.from, pids.contains(pid), client.to.map(pids.contains) != false {
          connections.append(
            Connection(
              pid: pid, localPort: own, remotePort: client.port, peerIsThisMac: isOnThisMac))
        }
        if let pid = client.to, pids.contains(pid), client.from.map(pids.contains) != false {
          connections.append(
            Connection(
              pid: pid, localPort: client.port, remotePort: own, peerIsThisMac: isOnThisMac))
        }
      }

      // Both ends of a link and of a pipe have a number of their own.
      func ends(_ index: Int) -> (UInt64, UInt64) { (UInt64(2 * index + 1), UInt64(2 * index + 2)) }
      func bothRun(_ from: Int32, _ to: Int32) -> Bool { pids.contains(from) && pids.contains(to) }
      let linkEnds = links.enumerated().filter { bothRun($1.from, $1.to) }.flatMap { index, link in
        [
          SocketLink(
            pid: link.from, socket: ends(index).0, peer: ends(index).1, isAccepted: false),
          SocketLink(pid: link.to, socket: ends(index).1, peer: ends(index).0, isAccepted: true),
        ]
      }
      let pipeEnds = pipes.enumerated().filter { bothRun($1.from, $1.to) }.flatMap { index, pipe in
        [
          PipeEnd(pid: pipe.from, pipe: ends(index).0, peer: ends(index).1, isWriting: true),
          PipeEnd(
            pid: pipe.to, pipe: ends(index).1, peer: ends(index).0, isWriting: false,
            isInput: pipe.isInput),
        ]
      }

      return SocketTable(
        listeners: listeners.filter { pids.contains($0.pid) }, connections: connections,
        links: linkEnds, datagramPorts: datagramPorts.filter { pids.contains($0.pid) },
        pipes: pipeEnds, unixListeners: Set(links.map(\.to)).intersection(pids),
        unreadable: unreadable.intersection(pids))
    }
  }

  /// Something launchd runs on the made-up Mac.
  nonisolated struct DemoItem: Sendable {
    let label: String
    var program: String?
    var script: String?
    var restart = LaunchItem.Restart.never
    var everySeconds: Int?
    var hasSchedule = false
    var isApple = false
    var isSystemWide = false
    var fetchesOrDecodes = false
    /// The process it runs as.
    var pid: Int32?
    /// How it ended the last time: with this code, or by the signal with this number when it is
    /// below zero.
    var lastExit: Int32 = 0
    /// How many days ago its file was changed for the last time.
    var days = 90.0
    /// Whether launchd did not have it yet when it was asked for the first time.
    var isNew = false

    init(_ label: String, _ program: String? = nil, _ change: (inout Self) -> Void = { _ in }) {
      self.label = label
      self.program = program
      change(&self)
    }

    private var file: String {
      if isApple { return "/System/Library/LaunchAgents/\(label).plist" }
      return (isSystemWide ? "/Library/LaunchDaemons/" : "/Users/demo/Library/LaunchAgents/")
        + "\(label).plist"
    }

    var item: LaunchItem {
      let changedAt = DemoHistory.now - days * 86_400
      return LaunchItem(
        label: label, file: file, program: program, script: script, restart: restart,
        everySeconds: everySeconds, hasSchedule: hasSchedule, isApple: isApple,
        isSystemWide: isSystemWide, fetchesOrDecodes: fetchesOrDecodes,
        stamp: FileStamp(at: changedAt, size: 640), changedAt: changedAt)
    }
  }

  extension [DemoItem] {
    /// What launchd answers.
    ///
    /// - Parameters:
    ///   - pids: What runs by now.
    ///   - isFirst: Whether it is asked for the first time.
    nonisolated func state(at date: Date, running pids: Set<Int32>, isFirst: Bool) -> LaunchState {
      let known = filter { !isFirst || !$0.isNew }
      func domain(isSystemWide: Bool) -> LaunchState.Domain {
        let items = known.filter { $0.isSystemWide == isSystemWide }
        let running = items.compactMap { item in
          item.pid.flatMap { pids.contains($0) ? ($0, item.label) : nil }
        }
        return LaunchState.Domain(
          labelByPID: Dictionary(uniqueKeysWithValues: running),
          lastExit: Dictionary(uniqueKeysWithValues: items.map { ($0.label, $0.lastExit) }),
          items: Dictionary(uniqueKeysWithValues: items.map { ($0.label, $0.item) }))
      }
      let programs = known.filter { !$0.isApple }.flatMap { [$0.program, $0.script] }
        .compactMap(\.self)
      return LaunchState(
        readAt: date, person: domain(isSystemWide: false), system: domain(isSystemWide: true),
        programs: Dictionary(
          programs.map { ($0, .ofPrograms) }, uniquingKeysWith: { first, _ in first }))
    }
  }

  nonisolated extension FileStamp {
    init(at date: Date, size: Int64) {
      self.init(
        size: size, modifiedSeconds: Int(date.timeIntervalSince1970), modifiedNanoseconds: 0)
    }

    /// Every program was there long before it was started.
    static var ofPrograms: FileStamp {
      FileStamp(at: DemoHistory.now - 60 * 86_400, size: 8_400_000)
    }
  }
#endif
