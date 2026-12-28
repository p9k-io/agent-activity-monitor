import AAMCore
import Darwin
import Foundation
import IOKit.pwr_mgt

/// Who keeps this Mac awake, as macOS tells everybody, and how often some processes have called the
/// system.
public struct SystemStillness: StillnessSource {
  /// The kinds of requests to stay awake that macOS documents.
  private static let kinds = [
    kIOPMAssertPreventUserIdleSystemSleep, kIOPMAssertPreventUserIdleDisplaySleep,
    kIOPMAssertionTypePreventSystemSleep, kIOPMAssertNetworkClientActive,
    kIOPMAssertPreventDiskIdle,
  ]

  public init() {}

  public func signs(of pids: [Int32]) -> StillnessSigns? {
    Self.keepAwake(
      requests: Self.answer(to: IOPMCopyAssertionsByProcess),
      levels: Self.answer(to: IOPMCopyAssertionsStatus)
    ).map { keepAwake in
      let calls = pids.compactMap { pid in Self.calls(of: pid).map { (pid, $0) } }
      return StillnessSigns(
        calls: Dictionary(calls, uniquingKeysWith: { $1 }), keepAwake: keepAwake)
    }
  }

  // MARK: Calls

  private static func calls(of pid: Int32) -> Int? {
    var info = proc_taskinfo()
    let size = Int32(MemoryLayout<proc_taskinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
    return calls(in: info.pti_syscalls_unix)
  }

  /// - Parameter counter: What the system has counted since the process started. It stops at the
  ///   largest number there is room for, and then nobody can tell.
  static func calls(in counter: Int32) -> Int? {
    (0..<Int32.max).contains(counter) ? Int(counter) : nil
  }

  // MARK: Staying awake

  private static func answer(
    to question: (UnsafeMutablePointer<Unmanaged<CFDictionary>?>?) -> IOReturn
  ) -> CFDictionary? {
    var answer: Unmanaged<CFDictionary>?
    let result = question(&answer)
    let dictionary = answer?.takeRetainedValue()
    return result == kIOReturnSuccess ? dictionary : nil
  }

  /// Everybody whose request is in force, whatever kind it is: each of them says that somebody
  /// still wants something of this Mac.
  ///
  /// - Parameters:
  ///   - requests: The requests of each process. macOS reports success and gives nothing when
  ///     there are none, but also when it could not find out.
  ///   - levels: What the requests of each kind add up to. That is there whenever macOS answers
  ///     at all, so it tells the two apart.
  static func keepAwake(requests: CFDictionary?, levels: CFDictionary?) -> Set<Int32>? {
    guard let requests else {
      let levels = levels as? [String: Int]
      return levels.map { levels in kinds.allSatisfy { levels[$0] == 0 } } == true ? [] : nil
    }
    guard let requests = requests as? [Int32: [[String: Any]]] else { return nil }
    return Set(
      requests.filter { _, requests in
        requests.contains { $0[kIOPMAssertionLevelKey] as? Int != kIOPMAssertionLevelOff }
      }.keys)
  }
}
