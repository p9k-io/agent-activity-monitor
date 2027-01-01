/// Who needs somebody to stay at the other end of a pipe, as in `server | tee server.log`.
extension LookIndex {
  /// Who writes to some processes or reads what they write, and may end when they do. They do not
  /// end with them as a Cleanup sees it.
  func partners(of pids: Set<Int32>, in sockets: SocketTable) -> Peers {
    var partners = Peers()
    for pid in pids {
      let found = self.partners(of: pid, in: sockets)
      partners.pids.formUnion(found.pids)
      partners.unknown += found.unknown
    }
    partners.pids.subtract(pids)
    return partners
  }

  /// Every process is judged with all it has started, so the same one is asked about again and
  /// again.
  private func partners(of pid: Int32, in sockets: SocketTable) -> Peers {
    if let known = partnersByPID[pid] { return known }
    var partners = readers(of: pid, in: sockets)
    let writers = writers(to: pid, in: sockets)
    partners.pids.formUnion(writers.pids)
    partners.unknown += writers.unknown
    partnersByPID[pid] = partners
    return partners
  }

  /// Whoever writes ends with its next line when nobody reads any more.
  private func writers(to pid: Int32, in sockets: SocketTable) -> Peers {
    withoutStarters(of: [pid], sockets.writers(to: [pid]))
  }

  /// Many a program ends when there is nothing more to read, also one that has other work to do:
  /// `tail -f /dev/null | esbuild in.js --watch` is there to prevent that.
  ///
  /// A Harness goes on. It reads what its tools print, and the shell that would tell that it has
  /// started one of them is often gone. Only what it reads as its input keeps it running, as in
  /// `feed | claude -p`. A filter has nothing to do then, so it is about whoever reads from that.
  private func readers(of pid: Int32, in sockets: SocketTable) -> Peers {
    var readers = Peers()
    var filters: Set<Int32> = []
    var writers = [pid]
    while let writer = writers.popLast() {
      let found = withoutStarters(
        of: writer == pid ? [pid] : [pid, writer], sockets.readers(of: [writer]))
      readers.unknown += found.unknown
      for reader in found.pids where !onlyRuns(reader, oneOf: found.pids) {
        let process = tree.process(reader)
        if process.map(isFilter) == true {
          if filters.insert(reader).inserted { writers.append(reader) }
        } else if process.map(isHarness) != true || isInput(of: reader, from: writer, in: sockets) {
          readers.pids.insert(reader)
        }
      }
    }
    return readers
  }

  private func isInput(of reader: Int32, from writer: Int32, in sockets: SocketTable) -> Bool {
    sockets.inputWriters(to: [reader]).pids.contains(writer)
  }

  /// Whether a process has the pipe only because something it has started reads there, as in
  /// `server | npx pino-pretty`.
  private func onlyRuns(_ pid: Int32, oneOf readers: Set<Int32>) -> Bool {
    guard readers.count > 1, tree.process(pid).map(isMessenger) == true else { return false }
    return tree.descendants(of: pid).contains { readers.contains($0.pid) }
  }

  /// Leaves out whoever has started one of some processes. That is there to see it end, and goes
  /// on.
  private func withoutStarters(of pids: [Int32], _ peers: Peers) -> Peers {
    guard !peers.isEmpty else { return peers }
    let above = pids.flatMap(tree.ancestors).filter { $0.pid > 1 }
    // Whoever nobody can read runs for somebody else, and may be the one that has started it.
    let mayBeStarter = above.contains { $0.userID != planner.ownUser }
    return Peers(
      pids: peers.pids.subtracting(above.map(\.pid)), unknown: mayBeStarter ? 0 : peers.unknown)
  }
}
