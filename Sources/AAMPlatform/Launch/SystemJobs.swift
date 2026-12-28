import AAMCore
import Foundation

/// Asks launchd what it runs for the whole Mac. `launchctl list` tells that to nobody but the
/// administrator.
///
/// Apple has announced that the function for it will go one day and that nothing will take its
/// place. So it is looked for while the app runs, and without it nobody can tell.
enum SystemJobs {
  private typealias CopyAll = @convention(c) (CFString) -> Unmanaged<CFArray>?

  private static let library =
    "/System/Library/Frameworks/ServiceManagement.framework/ServiceManagement"

  /// The label of each process launchd runs for the whole Mac, whatever account it runs under, and
  /// how each of its items ended. What describes the items is not in the answer.
  static func domain() -> LaunchState.Domain? {
    guard let framework = dlopen(library, RTLD_LAZY),
      let function = dlsym(framework, "SMCopyAllJobDictionaries"),
      let name = dlsym(framework, "kSMDomainSystemLaunchd")
    else { return nil }
    let copyAll = unsafeBitCast(function, to: CopyAll.self)
    let system = name.assumingMemoryBound(to: CFString.self).pointee
    return domain(in: copyAll(system)?.takeRetainedValue())
  }

  /// Reads nothing but the labels, the processes and how they ended: the command lines are in there
  /// as well, and those can hold anything.
  ///
  /// - Returns: Nil when there is anything about a process in the answer that is not understood. That
  ///   one would pass for one that nobody keeps an eye on. An empty answer is none either, because
  ///   launchd always runs something for the whole Mac.
  static func domain(in jobs: CFArray?) -> LaunchState.Domain? {
    guard let jobs = jobs as? [[String: Any]], !jobs.isEmpty else { return nil }
    var labels: [Int32: String] = [:]
    var lastExit: [String: Int32] = [:]
    for job in jobs {
      guard let label = job["Label"] as? String else { return nil }
      if let status = job["LastExitStatus"] as? NSNumber {
        lastExit[label] = exit(status.int64Value)
      }
      guard let process = job["PID"] else { continue }
      guard let pid = (process as? NSNumber)?.int32Value else { return nil }
      if pid > 0 { labels[pid] = label }
    }
    return LaunchState.Domain(labelByPID: labels, lastExit: lastExit)
  }

  /// How a job ended the last time, the way `launchctl list` puts it: with this code, or by the
  /// signal with this number when it is below zero. Nil for what is no end.
  ///
  /// - Parameter status: What `wait` tells about a process that has ended. The signal is in the
  ///   lowest seven bits, and the code in the byte above them.
  private static func exit(_ status: Int64) -> Int32? {
    guard (0...0xFFFF).contains(status) else { return nil }
    let signal = Int32(status & 0x7F)
    if signal == 0 { return Int32(status >> 8) }
    return signal < 0x7F ? -signal : nil
  }
}
