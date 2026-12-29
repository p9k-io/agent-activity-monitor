import AAMCore
import Darwin
import Foundation

/// The identity of a process as the kernel's process table holds it.
public struct KernelProcess: Sendable, Equatable {
  public let key: ProcessRecord.Key
  public let parentPID: Int32
  public let groupID: Int32
  public let userID: UInt32
  /// Ended, but not yet collected by its parent.
  public let isZombie: Bool
  /// Stopped for the time being, until somebody lets it go on.
  public let isSuspended: Bool
  public let hasTerminal: Bool
  /// The first characters of the program's name. It changes when the process replaces its
  /// program.
  public let shortName: String
  /// Whether the process has asked the system to throw away a polite request to end.
  public let ignoresPoliteRequest: Bool
  /// Whether the process has asked not to hear of its children ending. The system then collects
  /// them itself and credits the process with the CPU time of each of them twice.
  public let countsChildrenTwice: Bool

  public var pid: Int32 { key.pid }
  public var startedAt: Date { key.startedAt }
}

/// Reads the kernel's process table. It is readable for every process, whoever owns it, and
/// holds identity only: no CPU time, no memory, no path.
public enum KernelProcessTable {
  private static let suspendedStatus: Int8 = 4
  private static let zombieStatus: Int8 = 5
  private static let noTerminal: Int32 = -1
  /// Signal 15, the polite request to end, as a member of a set of signals.
  private static let politeRequest: sigset_t = 1 << (15 - 1)

  public static func read() -> [KernelProcess] {
    var name = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
    // More than a Mac lets run. What stays empty takes no memory, and to ask first how many there
    // are takes longer, and by the time they are read there may be more.
    var room = 16_384
    while true {
      var error: Int32 = 0
      let entries = [kinfo_proc](unsafeUninitializedCapacity: room) { entries, count in
        var size = entries.count * MemoryLayout<kinfo_proc>.stride
        error = sysctl(&name, 4, entries.baseAddress, &size, nil, 0) == 0 ? 0 : errno
        count = error == 0 ? size / MemoryLayout<kinfo_proc>.stride : 0
      }
      guard error == ENOMEM else { return entries.compactMap(process) }
      room *= 2
    }
  }

  /// The process with this identifier, or nil when there is none.
  public static func process(_ pid: Int32) -> KernelProcess? {
    var entry = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&name, 4, &entry, &size, nil, 0) == 0, size > 0, entry.kp_proc.p_pid == pid
    else { return nil }
    return process(entry)
  }

  private static func process(_ entry: kinfo_proc) -> KernelProcess? {
    guard entry.kp_proc.p_pid > 0 else { return nil }
    let started = entry.kp_proc.p_starttime
    return KernelProcess(
      key: ProcessRecord.Key(
        pid: entry.kp_proc.p_pid,
        startedAt: Date(
          timeIntervalSince1970: Double(started.tv_sec) + Double(started.tv_usec) / 1_000_000)),
      parentPID: entry.kp_eproc.e_ppid,
      groupID: entry.kp_eproc.e_pgid,
      userID: entry.kp_eproc.e_ucred.cr_uid,
      isZombie: entry.kp_proc.p_stat == zombieStatus,
      isSuspended: entry.kp_proc.p_stat == suspendedStatus,
      hasTerminal: entry.kp_eproc.e_tdev != noTerminal,
      shortName: withUnsafeBytes(of: entry.kp_proc.p_comm) {
        String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
      },
      ignoresPoliteRequest: entry.kp_proc.p_sigignore & politeRequest != 0,
      countsChildrenTwice: entry.kp_proc.p_flag & P_NOCLDWAIT != 0
    )
  }
}
