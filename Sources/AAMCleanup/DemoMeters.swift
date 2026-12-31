#if DEBUG
  import AAMCore
  import Foundation

  /// Owns only the made-up rows in Services. There is no system reader or sender here.
  public actor DemoMeters: BackgroundActing {
    public nonisolated let isDemo = true
    public nonisolated let isRestricted = false
    private let items: [LaunchItem]
    private var running: [String: ProcessRecord.Key] = [:]
    private var next: Int32 = 42010
    private var pending: UUID?
    private var time: Date

    public init(home: String, now: Date, cases: Bool) {
      time = now
      let labels =
        ["example.memory", "example.disk"] + (cases ? ["example.partial", "example.changed"] : [])
      items = labels.map { label in
        let kind: Meter.Kind = label == "example.memory" ? .memory : .disk
        return LaunchItem(
          label: label, file: "\(home)/Library/LaunchAgents/\(label).plist",
          program: kind.rawValue, triggers: kind == .memory ? [.load] : [])
      }
      for (index, label) in labels.enumerated() where label != "example.disk" {
        running[label] = .init(pid: 42000 + Int32(index), startedAt: now - 120)
      }
    }

    public func inventory(
      at date: Date, other: [LaunchItem] = [], exits: [String: Int32] = [:],
      available: Bool = true
    ) -> LaunchInventory {
      time = date
      var statuses = exits
      for item in items { statuses[item.label] = 0 }
      let labels = Dictionary(uniqueKeysWithValues: running.map { ($0.value.pid, $0.key) })
      return LaunchInventory(
        readAt: date, person: .init(labelByPID: labels, lastExit: statuses),
        system: available ? .init() : nil, files: items + other, keys: Array(running.values),
        incompleteFiles: false)
    }

    public func propose(_ action: BackgroundAction, for row: LaunchInventory.Row) -> Result<
      BackgroundProposal, BackgroundRefusal
    > {
      pending = nil
      guard let item = items.first(where: { $0.label == row.label }),
        inventory(at: time).rows.contains(row),
        (running[row.label] == nil) == (action == .start),
        let path = item.program,
        let meter = Meter(path == Meter.Kind.memory.rawValue ? [path, "5"] : [path, "-w", "5"])
      else { return .failure(.changed) }
      let identity = MeterIdentity(
        user: 501, file: item.file, inode: 1, device: 1,
        stamp: .init(size: 1, modifiedSeconds: 1, modifiedNanoseconds: 0),
        changedSeconds: 1, changedNanoseconds: 0, meter: meter,
        runAtLoad: item.triggers.contains(.load))
      let proposal = BackgroundProposal(
        action: action, row: row,
        reading: MeterReading(identity: identity, process: running[row.label]))
      pending = proposal.id
      return .success(proposal)
    }

    public func cancel(_ proposal: BackgroundProposal) {
      if pending == proposal.id { pending = nil }
    }

    public func confirm(_ proposal: BackgroundProposal) -> BackgroundOutcome {
      guard pending == proposal.id else { return .refused(.expired) }
      pending = nil
      guard ContinuousClock.now < proposal.expires else { return .refused(.expired) }
      let label = proposal.row.label
      if label == "example.changed" {
        running[label] = newProcess()
        return .refused(.changed)
      }
      if proposal.action != .start {
        running[label] = nil
        if proposal.action == .stop { return .stopped }
        if label == "example.partial" { return .partial(.notRunning) }
      }
      let key = newProcess()
      running[label] = key
      return proposal.action == .start ? .started(key) : .restarted(key)
    }

    private func newProcess() -> ProcessRecord.Key {
      defer { next += 1 }
      return .init(pid: next, startedAt: time)
    }
  }
#endif
