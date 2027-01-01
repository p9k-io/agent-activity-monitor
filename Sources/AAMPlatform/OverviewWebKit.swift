import AAMCore
import AppKit

/// A separate check for the read-only application totals. The sampler's first matching file
/// cannot rule out a second application's storage, and its display name is not an identifier.
public enum OverviewWebKit {
  public static func evidence(for sample: Sample) -> WebKitEvidence {
    let pages = sample.facts.inducedLoad.filter {
      if case .webContent = $0.kind { return true }
      return false
    }
    guard !pages.isEmpty else { return WebKitEvidence() }
    let deadline = ContinuousClock.now + .milliseconds(250)
    let names = Set(pages.map(\.program.name))
    var result = WebKitEvidence()
    for profile in sample.profiles {
      guard case .application(let name) = profile.belonging, names.contains(name),
        profile.process.isListedAsApplication
      else { continue }
      guard !Task.isCancelled, ContinuousClock.now < deadline else { return WebKitEvidence() }
      let key = profile.id
      guard KernelProcessTable.process(key.pid)?.key == key,
        let application = NSRunningApplication(processIdentifier: key.pid),
        application.executableURL?.path == profile.process.executablePath,
        application.bundleURL?.path == SystemPlaces.application(of: profile.process.executablePath),
        let identifier = application.bundleIdentifier,
        KernelProcessTable.process(key.pid)?.key == key
      else { continue }
      result.bundles[key] = identifier
    }
    let known = Set(result.bundles.values)
    let files = LibprocOpenFiles()
    for page in pages {
      guard case .webContent(let identifier) = page.kind, known.contains(identifier) else {
        continue
      }
      for key in page.processes {
        guard !Task.isCancelled, ContinuousClock.now < deadline else { return result }
        guard KernelProcessTable.process(key.pid)?.key == key,
          let found = storage(of: key.pid, files: files, deadline: deadline),
          KernelProcessTable.process(key.pid)?.key == key
        else { continue }
        result.storage[key] = found
      }
    }
    return result
  }

  /// Keep looking after the first path, stopping on a conflict. The open-file list and
  /// the memory map can each have evidence that the other lacks.
  public static func storage(
    of pid: Int32, files: any OpenFileListing,
    deadline: ContinuousClock.Instant? = nil
  ) -> String? {
    var owner: String?
    func conflict(_ path: String) -> Bool {
      if Task.isCancelled || deadline.map({ ContinuousClock.now >= $0 }) == true { return true }
      guard let identifier = WebContentLinker.application(in: path) else { return false }
      if let owner { return identifier != owner }
      owner = identifier
      return false
    }
    guard !files.openFiles(of: pid).contains(where: conflict),
      files.firstMappedFile(of: pid, where: conflict) == nil,
      deadline.map({ ContinuousClock.now < $0 }) ?? true
    else { return nil }
    return owner
  }
}
