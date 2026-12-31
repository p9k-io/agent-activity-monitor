import AAMCore
import AAMPlatform
import Foundation

public enum BackgroundAction: String, Sendable {
  case start = "Start"
  case stop = "Stop"
  case restart = "Restart"
}

public enum BackgroundRefusal: String, Error, Sendable {
  case restricted = "Background actions are disabled in this build's environment."
  case unsupported = "Only personal memory and disk meters in your graphical login are supported."
  case unverified = "Couldn't verify the loaded Background item, its file and its process."
  case changed = "The Background item or its process changed. Check it again."
  case dependency = "Another program or a remote connection may depend on this item."
  case session = "Couldn't rule out a Session or work you chose to keep."
  case keepUnknown =
    "Couldn't read what you chose to keep. Try again when the app can read its data."
  case expired = "Ask for a new confirmation."
  case busy = "Another Background action is in progress."
  case stillRunning = "The process was still running at the last check."
  case notRunning = "The Background item wasn't running at the last check."
}

public struct BackgroundProposal: Sendable, Identifiable {
  public let id: UUID
  public let action: BackgroundAction
  public let row: LaunchInventory.Row
  public let impact: String
  public let autoReturn: String
  public var program: String { reading.identity.meter.kind.rawValue }
  public var interval: Int { reading.identity.meter.seconds }
  let reading: MeterReading
  let expires: ContinuousClock.Instant

  init(action: BackgroundAction, row: LaunchInventory.Row, reading: MeterReading) {
    self.id = UUID()
    self.action = action
    self.row = row
    self.reading = reading
    expires = .now + .seconds(60)
    let measurement = reading.identity.meter.kind == .memory ? "memory use" : "disk activity"
    impact =
      switch action {
      case .start: "Start measuring \(measurement)."
      case .stop: "Stop measuring \(measurement)."
      case .restart: "Interrupt measurement of \(measurement). It may stay stopped if Start fails."
      }
    autoReturn =
      reading.identity.runAtLoad
      ? "It can start again at login. The login setting stays the same."
      : "The file doesn't request a start at login. The item stays registered."
  }
}

public enum BackgroundOutcome: Sendable, Equatable {
  case started(ProcessRecord.Key)
  case stopped
  case restarted(ProcessRecord.Key)
  case refused(BackgroundRefusal)
  /// A request was attempted. Its effect could not be confirmed.
  case failed(BackgroundRefusal)
  /// Stop was verified. A new measurement could not be confirmed.
  case partial(BackgroundRefusal)
}

/// One instance for the app. A new proposal supersedes the old one.
public actor BackgroundControl: BackgroundActing {
  public nonisolated var isDemo: Bool { false }
  public nonisolated var isRestricted: Bool { restricted() }
  typealias Read =
    @Sendable (LaunchInventory.Row, Bool) async -> Result<MeterReading, BackgroundRefusal>
  typealias Send = @Sendable (BackgroundAction, String, MeterReading) -> Bool
  private let restricted: @Sendable () -> Bool
  private let read: Read
  private let send: Send
  private let retries: Int
  private var pending: UUID?
  private var busy = false

  /// Supply model.newest, with profiles and sockets. Never construct this in a demo.
  public init(newest: @escaping @Sendable () async -> Sample?) {
    self.init(newest: newest, system: { MeterJob.live })
  }

  init(
    newest: @escaping @Sendable () async -> Sample?, system: @escaping @Sendable () -> MeterSystem
  ) {
    self.init(
      restricted: { system().restricted() },
      read: { row, checking in
        let sample = checking ? await newest() : nil
        return MeterJob.read(row, checking: checking, sample: sample, using: system())
      },
      send: { action, label, reading in
        MeterJob.send(action, label: label, reading: reading, using: system())
      }, retries: 4)
  }

  init(
    restricted: @escaping @Sendable () -> Bool, read: @escaping Read, send: @escaping Send,
    retries: Int
  ) {
    self.restricted = restricted
    self.read = read
    self.send = send
    self.retries = retries
  }

  public func propose(_ action: BackgroundAction, for row: LaunchInventory.Row) async -> Result<
    BackgroundProposal, BackgroundRefusal
  > {
    guard !busy else { return .failure(.busy) }
    pending = nil
    guard !restricted() else { return .failure(.restricted) }
    guard row.domain == .person, row.sources.contains(.userJobList),
      let item = row.item, !item.isApple, !item.isSystemWide, !item.runsWithoutDesktop,
      item.restart == .never, item.everySeconds == nil, !item.hasSchedule,
      item.triggers.isSubset(of: [.load]), MeterListing.supports(row.label)
    else { return .failure(.unsupported) }
    let expected: ProcessRecord.Key?
    switch row.state {
    case .notRunning where action == .start: expected = nil
    case .running(let pid) where action != .start:
      guard let date = row.startedAt, pid > 1 else { return .failure(.unverified) }
      expected = .init(pid: pid, startedAt: date)
    default: return .failure(.changed)
    }
    busy = true
    defer { busy = false }
    let reading: MeterReading
    switch await read(row, true) {
    case .failure(let reason): return .failure(reason)
    case .success(let value): reading = value
    }
    guard reading.process == expected, reading.identity.file == item.file,
      reading.identity.meter.kind.rawValue == item.program,
      item.stamp == nil || item.stamp == reading.identity.stamp,
      reading.identity.runAtLoad == item.triggers.contains(.load)
    else { return .failure(.changed) }
    let proposal = BackgroundProposal(action: action, row: row, reading: reading)
    pending = proposal.id
    return .success(proposal)
  }

  public func cancel(_ proposal: BackgroundProposal) {
    if pending == proposal.id { pending = nil }
  }

  /// Call only from the affirmative button of the dialog showing this proposal.
  public func confirm(_ proposal: BackgroundProposal) async -> BackgroundOutcome {
    guard !busy, pending == proposal.id else { return .refused(.expired) }
    pending = nil
    busy = true
    defer { busy = false }
    let first: BackgroundAction = proposal.action == .start ? .start : .stop
    let outcome = await perform(first, proposal)
    guard proposal.action == .restart, outcome == .stopped else { return outcome }
    switch await perform(.start, proposal) {
    case .started(let key): return .restarted(key)
    case .failed(let reason), .refused(let reason): return .partial(reason)
    default: return .partial(.unverified)
    }
  }

  private func perform(_ action: BackgroundAction, _ proposal: BackgroundProposal) async
    -> BackgroundOutcome
  {
    guard !restricted() else { return .refused(.restricted) }
    guard !Task.isCancelled, ContinuousClock.now < proposal.expires else {
      return .refused(.expired)
    }
    let before: MeterReading
    switch await read(proposal.row, true) {
    case .failure(let reason): return .refused(reason)
    case .success(let reading): before = reading
    }
    guard before.identity == proposal.reading.identity,
      before.process == (action == .stop ? proposal.reading.process : nil)
    else { return .refused(.changed) }
    guard !restricted() else { return .refused(.restricted) }
    guard !Task.isCancelled, ContinuousClock.now < proposal.expires else {
      return .refused(.expired)
    }
    let accepted = send(action, proposal.row.label, before)
    let deadline = ContinuousClock.now + .seconds(2)
    for attempt in 0...retries {
      let after: MeterReading
      switch await read(proposal.row, false) {
      case .failure(.stillRunning)
      where action == .stop && accepted && attempt < retries
        && !Task.isCancelled && ContinuousClock.now < deadline:
        try? await Task.sleep(for: .milliseconds(150))
        continue
      case .failure(let reason): return .failed(reason)
      case .success(let reading): after = reading
      }
      guard after.identity == before.identity else { return .failed(.changed) }
      if action == .stop {
        if after.process == nil { return accepted ? .stopped : .failed(.notRunning) }
        guard after.process == before.process else { return .failed(.changed) }
      } else if let key = after.process {
        guard key != proposal.reading.process else { return .failed(.changed) }
        return accepted ? .started(key) : .failed(.stillRunning)
      }
      guard accepted, attempt < retries, !Task.isCancelled, ContinuousClock.now < deadline else {
        break
      }
      try? await Task.sleep(for: .milliseconds(150))
    }
    return .failed(action == .stop ? .stillRunning : .notRunning)
  }
}
