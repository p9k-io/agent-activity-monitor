import AAMCore
import Darwin
import Foundation

/// The figures of this Mac. Ticks and pages come from the statistics of the kernel, the start,
/// swap and the pressure on memory from `sysctl`, disk traffic from the registry of devices.
public struct SystemMachineSource: MachineSource {
  /// Asked for once: every call hands out one more right to it, and they would pile up.
  private static let host = mach_host_self()

  private let cores = ProcessInfo.processInfo.processorCount
  private let physicalMemory = ProcessInfo.processInfo.physicalMemory
  private let pageSize: UInt64

  public init() {
    var size: vm_size_t = 0
    host_page_size(Self.host, &size)
    pageSize = UInt64(size)
  }

  public func counters() -> MachineCounters? {
    // Traffic is measured by this time, so the drives come right after it.
    let takenAt = Date()
    let awake = Duration.nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)))
    guard let drives = Drive.attached(), let disk = Drive.traffic(of: drives),
      let ticks = ticks(), let memory = memory(), let startedAt = Self.time(of: "kern.boottime")
    else { return nil }
    return MachineCounters(
      takenAt: takenAt, startedAt: startedAt, awake: awake, cores: cores, busyTicks: ticks.busy,
      totalTicks: ticks.total, disk: disk, memory: memory)
  }

  private func ticks() -> (busy: UInt64, total: UInt64)? {
    guard
      let load = statistics(host_statistics, HOST_CPU_LOAD_INFO, host_cpu_load_info_data_t())
    else { return nil }
    let (user, system, idle, nice) = load.cpu_ticks
    let busy = UInt64(user) + UInt64(system) + UInt64(nice)
    return (busy, busy + UInt64(idle))
  }

  private func memory() -> MachineMemory? {
    guard
      let counts = statistics(host_statistics64, HOST_VM_INFO64, vm_statistics64_data_t()),
      let swap = Self.value(of: "vm.swapusage", xsw_usage()),
      let level = Self.value(of: "kern.memorystatus_vm_pressure_level", Int32())
    else { return nil }
    return MachineMemory(
      physical: physicalMemory,
      pages: MemoryPages(
        anonymous: UInt64(counts.internal_page_count), purgeable: UInt64(counts.purgeable_count),
        wired: UInt64(counts.wire_count), compressed: UInt64(counts.compressor_page_count),
        packed: counts.total_uncompressed_pages_in_compressor, swapped: counts.swapped_count,
        freed: Self.value(of: "vm.page_reusable_count", Int32()).flatMap(UInt64.init(exactly:))),
      pageSize: pageSize, swapUsed: swap.xsu_used, pressure: MemoryPressure(level: Int(level)))
  }

  /// When the Mac woke up last. Nil when it has not slept since it was started.
  public static func wokeAt() -> Date? {
    time(of: "kern.waketime")
  }

  /// Nil as well for what has not happened yet, which the kernel keeps as zero.
  private static func time(of name: String) -> Date? {
    guard let time = value(of: name, timeval()), time.tv_sec > 0 else { return nil }
    return Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000)
  }

  // MARK: Asking the kernel

  private typealias Statistics = (
    host_t, host_flavor_t, host_info_t?, UnsafeMutablePointer<mach_msg_type_number_t>?
  ) -> kern_return_t

  /// - Parameter empty: What the answer is written into.
  private func statistics<Answer: BitwiseCopyable>(
    _ ask: Statistics, _ flavor: host_flavor_t, _ empty: Answer
  ) -> Answer? {
    var answer = empty
    var count = mach_msg_type_number_t(
      MemoryLayout<Answer>.size / MemoryLayout<integer_t>.size)
    let status = withUnsafeMutablePointer(to: &answer) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        ask(Self.host, flavor, $0, &count)
      }
    }
    return status == KERN_SUCCESS ? answer : nil
  }

  /// What the kernel keeps under a name. Nil when it does not, or keeps something of another
  /// size there.
  /// - Parameter empty: What the value is written into.
  private static func value<Value: BitwiseCopyable>(of name: String, _ empty: Value) -> Value? {
    var value = empty
    var size = MemoryLayout<Value>.size
    guard sysctlbyname(name, &value, &size, nil, 0) == 0, size == MemoryLayout<Value>.size
    else { return nil }
    return value
  }
}
