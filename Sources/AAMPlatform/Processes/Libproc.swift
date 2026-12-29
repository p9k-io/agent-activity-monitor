import AAMCore
import Darwin
import Foundation

/// What libproc tells about a process of the current user. For processes of other users it
/// answers `EPERM`, except when it is asked for the path.
struct Libproc: Sendable {
  /// The facts that change all the time.
  struct Vitals {
    let cpuTime: Duration
    /// CPU time of the children that finished and were collected by the process.
    let collectedCPUTime: Duration
    let residentBytes: UInt64
    let footprintBytes: UInt64
    let disk: DiskBytes
  }

  private let markerNames: Set<String>
  private let secondsPerTick: Double
  let argumentBufferSize: Int

  init(markerNames: Set<String>) {
    self.markerNames = markerNames

    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    secondsPerTick = Double(timebase.numer) / Double(max(timebase.denom, 1)) / 1e9

    var maximum: Int32 = 0
    var size = MemoryLayout<Int32>.size
    var name = [CTL_KERN, KERN_ARGMAX]
    let found = sysctl(&name, 2, &maximum, &size, nil, 0) == 0 && maximum > 0
    argumentBufferSize = found ? Int(maximum) : 1 << 20
  }

  /// Nil when the process is gone or belongs to someone else. A zombie still has its totals.
  func vitals(of pid: pid_t) -> Vitals? {
    // The oldest version that has all of these. The later ones add up more, and that takes longer.
    var info = rusage_info_v2()
    let status = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
        proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
      }
    }
    guard status == 0 else { return nil }
    return Vitals(
      cpuTime: duration(info.ri_user_time, info.ri_system_time),
      collectedCPUTime: duration(info.ri_child_user_time, info.ri_child_system_time),
      residentBytes: info.ri_resident_size,
      footprintBytes: info.ri_phys_footprint,
      disk: DiskBytes(read: info.ri_diskio_bytesread, written: info.ri_diskio_byteswritten))
  }

  private func duration(_ userTicks: UInt64, _ systemTicks: UInt64) -> Duration {
    .seconds((Double(userTicks) + Double(systemTicks)) * secondsPerTick)
  }

  /// What stays the same until the process replaces its program. When nothing tells the path, the
  /// name the kernel has has to do.
  func origin(of process: KernelProcess, buffer: inout [UInt8]) -> ProcessRecord.Origin {
    let arguments = arguments(of: process.pid, buffer: &buffer)
    return ProcessRecord.Origin(
      executablePath: Self.executablePath(of: process.pid) ?? arguments?.executablePath
        ?? process.shortName,
      arguments: arguments?.arguments ?? [],
      workingDirectory: workingDirectory(of: process.pid),
      markers: arguments?.markers ?? [:])
  }

  static func executablePath(of pid: pid_t) -> String? {
    var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
    guard length > 0 else { return nil }
    return String(decoding: buffer.prefix(Int(length)).map(UInt8.init(bitPattern:)), as: UTF8.self)
  }

  private func workingDirectory(of pid: pid_t) -> String? {
    var info = proc_vnodepathinfo()
    let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
    let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) {
      String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
    }
    return path.isEmpty ? nil : path
  }

  private func arguments(of pid: pid_t, buffer: inout [UInt8]) -> ProcessArguments? {
    var name = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = buffer.count
    let status = buffer.withUnsafeMutableBytes { sysctl(&name, 3, $0.baseAddress, &size, nil, 0) }
    guard status == 0, size > 0 else { return nil }
    return ProcessArguments.parse(Array(buffer[..<size]), markerNames: markerNames)
  }
}
