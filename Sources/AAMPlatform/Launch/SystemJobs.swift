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

  /// The label of each process launchd runs for the whole Mac, whatever account it runs under.
  static func labels() -> [Int32: String]? {
    guard let framework = dlopen(library, RTLD_LAZY),
      let function = dlsym(framework, "SMCopyAllJobDictionaries"),
      let domain = dlsym(framework, "kSMDomainSystemLaunchd")
    else { return nil }
    let copyAll = unsafeBitCast(function, to: CopyAll.self)
    let system = domain.assumingMemoryBound(to: CFString.self).pointee
    return labels(in: copyAll(system)?.takeRetainedValue())
  }

  /// Reads nothing but the labels and the processes: the command lines are in there as well, and
  /// those can hold anything.
  ///
  /// - Returns: Nil when there is anything in the answer that is not understood: it may be about a
  ///   process, which would then pass for one that nobody keeps an eye on. An empty answer is none
  ///   either, because launchd always runs something for the whole Mac.
  static func labels(in jobs: CFArray?) -> [Int32: String]? {
    guard let jobs = jobs as? [[String: Any]], !jobs.isEmpty else { return nil }
    var labels: [Int32: String] = [:]
    for job in jobs {
      guard let label = job["Label"] as? String else { return nil }
      guard let process = job["PID"] else { continue }
      guard let pid = (process as? NSNumber)?.int32Value else { return nil }
      if pid > 0 { labels[pid] = label }
    }
    return labels
  }
}
