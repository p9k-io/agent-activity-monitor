import Foundation

/// What one process used between two looks.
public struct ProcessUsage: Sendable, Equatable {
  /// CPU use of the process itself, in percent of one core.
  public var ownPercent: Double
  /// CPU use of its children that finished in the meantime, as far as nobody counted it while
  /// they ran. In percent of one core.
  public var collectedPercent: Double
  /// Bytes read from the disk.
  public var readPerSecond: Double
  /// Bytes written to the disk.
  public var writtenPerSecond: Double

  public init(
    ownPercent: Double = 0, collectedPercent: Double = 0, readPerSecond: Double = 0,
    writtenPerSecond: Double = 0
  ) {
    self.ownPercent = ownPercent
    self.collectedPercent = collectedPercent
    self.readPerSecond = readPerSecond
    self.writtenPerSecond = writtenPerSecond
  }

  public var cpuPercent: Double { ownPercent + collectedPercent }
  /// Bytes read and written together.
  public var diskPerSecond: Double { readPerSecond + writtenPerSecond }

  /// Adds what another one used.
  ///
  /// - Parameter weight: How much of it counts, for an average over several looks.
  mutating func add(_ other: ProcessUsage, weight: Double = 1) {
    ownPercent += other.ownPercent * weight
    collectedPercent += other.collectedPercent * weight
    readPerSecond += other.readPerSecond * weight
    writtenPerSecond += other.writtenPerSecond * weight
  }
}

/// What each process used between two looks.
public struct Usage: Sendable {
  /// Keep availability beside the rates in the same dictionary. Sums can still use a known
  /// component (writes, for instance) even when a whole resource cannot be shown.
  struct Measurement: Sendable {
    var rates = ProcessUsage()
    var hasCPU = false
    var hasDisk = false
  }

  private let byProcess: [ProcessRecord.Key: Measurement]

  /// Unlike the subscript, distinguishes an absent measurement from an idle process.
  func measured(_ key: ProcessRecord.Key) -> Measurement? { byProcess[key] }

  /// What was used between two snapshots for which every process was read. Whoever looks again
  /// and again keeps a `UsageMeter` instead.
  public init(
    previous: Snapshot, current: Snapshot, cores: Int = ProcessInfo.processInfo.processorCount
  ) {
    var meter = UsageMeter(cores: cores)
    _ = meter.measure(previous)
    self = meter.measure(current) ?? Usage([:])
  }

  /// CPU use given directly, for processes measured some other way.
  public init(_ percentByKey: [ProcessRecord.Key: Double]) {
    byProcess = percentByKey.mapValues { percent in
      guard percent.isFinite, percent >= 0 else { return Measurement() }
      return Measurement(rates: ProcessUsage(ownPercent: percent), hasCPU: true)
    }
  }

  init(byProcess: [ProcessRecord.Key: ProcessUsage]) {
    self.byProcess = byProcess.mapValues { Measurement(rates: $0, hasCPU: true, hasDisk: true) }
  }

  init(measurements: [ProcessRecord.Key: Measurement]) { byProcess = measurements }

  /// This measurement for the processes `includes` accepts, and nothing for the rest.
  public func limited(to includes: (ProcessRecord.Key) -> Bool) -> Usage {
    Usage(measurements: byProcess.filter { includes($0.key) })
  }

  /// Both measurements together. Where both know a process, `other` wins.
  public func merging(_ other: Usage) -> Usage {
    Usage(measurements: byProcess.merging(other.byProcess) { _, theirs in theirs })
  }

  /// Zero for a process this measurement knows nothing about.
  public subscript(key: ProcessRecord.Key) -> ProcessUsage {
    byProcess[key]?.rates ?? ProcessUsage()
  }

  /// In percent of one core, with what finished children of the process used. Zero for a
  /// process this measurement knows nothing about.
  public func cpuPercent(of key: ProcessRecord.Key) -> Double {
    self[key].cpuPercent
  }
}

extension Duration {
  var seconds: Double {
    Double(components.seconds) + Double(components.attoseconds) / 1e18
  }
}
