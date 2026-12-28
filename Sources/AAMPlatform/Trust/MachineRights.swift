import AAMCore
import Darwin
import Foundation
import Security
import Synchronization

/// Asks macOS which running programs it lets run virtual machines.
///
/// It is asked about the process and not about the file it was started from, because after an
/// update that is another one or gone.
public final class MachineRights: MachineRightsSource {
  /// Each of these is enough. The last one is what the second was called before macOS 11.
  private static let names = [
    "com.apple.security.virtualization", "com.apple.security.hypervisor", "com.apple.vm.hypervisor",
  ]

  /// What macOS has said about each process, with the program it ran then.
  private let answers = Mutex<[ProcessRecord.Key: (program: String, isHolder: Bool)]>([:])

  public init() {}

  /// A process keeps its rights for as long as it runs the same program, so each is asked about
  /// once.
  public func holders(among processes: [ProcessRecord]) -> Set<Int32> {
    answers.withLock { answers in
      var holders: Set<Int32> = []
      var current: [ProcessRecord.Key: (program: String, isHolder: Bool)] = [:]
      for process in processes where !process.isZombie {
        let known = answers[process.key].flatMap {
          $0.program == process.executablePath ? $0.isHolder : nil
        }
        guard let isHolder = known ?? Self.isHolder(process.pid) else {
          holders.insert(process.pid)
          continue
        }
        current[process.key] = (process.executablePath, isHolder)
        if isHolder { holders.insert(process.pid) }
      }
      answers = current
      return holders
    }
  }

  /// Nil when macOS does not say.
  static func isHolder(_ pid: pid_t) -> Bool? {
    var name = mach_port_name_t(MACH_PORT_NULL)
    guard task_name_for_pid(mach_task_self_, pid, &name) == KERN_SUCCESS else { return nil }
    defer { mach_port_deallocate(mach_task_self_, name) }
    var token = audit_token_t()
    var count = mach_msg_type_number_t(
      MemoryLayout<audit_token_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &token) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(name, task_flavor_t(TASK_AUDIT_TOKEN), $0, &count)
      }
    }
    guard result == KERN_SUCCESS, let task = SecTaskCreateWithAuditToken(nil, token),
      let rights = SecTaskCopyValuesForEntitlements(task, names as CFArray, nil) as? [String: Any]
    else { return nil }
    return names.contains { rights[$0] as? Bool == true }
  }
}
