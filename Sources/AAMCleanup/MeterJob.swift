import AAMCore
import AAMPlatform
import Darwin
import Foundation

enum MeterJob {
  private typealias CopyJob = @convention(c) (CFString, CFString) -> Unmanaged<CFDictionary>?
  private static let library =
    "/System/Library/Frameworks/ServiceManagement.framework/ServiceManagement"

  private static func loaded(_ label: String) -> [String: Any]? {
    guard let framework = dlopen(library, RTLD_LAZY)
    else { return nil }
    defer { dlclose(framework) }
    guard let function = dlsym(framework, "SMJobCopyDictionary"),
      let name = dlsym(framework, "kSMDomainUserLaunchd")
    else { return nil }
    let copy = unsafeBitCast(function, to: CopyJob.self)
    let domain = name.assumingMemoryBound(to: CFString.self).pointee
    return copy(domain, label as CFString)?.takeRetainedValue() as? [String: Any]
  }

  static var restricted: Bool {
    getenv(OnlyEnd.variable) != nil || getuid() == 0 || geteuid() != getuid()
  }

  static func read(_ row: LaunchInventory.Row, checking: Bool, sample: Sample?) -> Result<
    MeterReading, BackgroundRefusal
  > {
    guard !restricted else { return .failure(.restricted) }
    guard !checking || sample?.hasReadKept == true else { return .failure(.keepUnknown) }
    let user = getuid()
    let label = row.label
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let path = home + "/Library/LaunchAgents/" + label + ".plist"
    guard MeterListing.supports(label), row.item?.file == path,
      row.domain == .person
    else { return .failure(.unsupported) }
    let files = ServiceFiles()
    guard let file = MeterFile(path, user: user, files: files) else { return .failure(.unverified) }
    guard let words = file.fields["ProgramArguments"] as? [String], let meter = Meter(words)
    else { return .failure(.unsupported) }
    guard CodeSignatures().read(meter.kind.rawValue).signer == .apple,
      MeterFile.unique(label: label, path: path, home: home, files: files)
    else { return .failure(.dependency) }
    let began = Date.now
    guard let text = LaunchdItems.controlList.output(),
      let listing = MeterListing(text, label: label),
      let registration = MeterRegistration(
        label: label, file: file.fields, loaded: loaded(label), pid: listing.pid),
      file.unchanged(path, files: files), !restricted
    else { return .failure(.unverified) }
    let identity = MeterIdentity(
      user: user, file: path, inode: file.inode, device: file.device,
      stamp: file.stamp, changedSeconds: file.changed.tv_sec,
      changedNanoseconds: file.changed.tv_nsec,
      meter: registration.meter, runAtLoad: registration.runAtLoad)
    let table = KernelProcessTable.read()
    guard !table.isEmpty else { return .failure(.unverified) }
    if checking {
      let key = table.first(where: { $0.pid == listing.pid })?.key
      guard key?.pid == listing.pid, let sample, permits(sample, key: key, label: label, now: .now)
      else { return .failure(.session) }
    }
    guard let pid = listing.pid else {
      // The listing can change before the old process actually leaves the process table.
      if case .running(let old) = row.state,
        table.contains(where: { $0.pid == old && !$0.isZombie })
      {
        return .failure(.stillRunning)
      }
      return .success(MeterReading(identity: identity, process: nil))
    }
    let source = SystemProcessSource(markerNames: ["CLAUDE_CODE_SESSION_ID", "OPENCODE_SESSION_ID"])
    guard let process = source.record(for: pid), process.startedAt <= began,
      table.first(where: { $0.pid == pid })?.key == process.key,
      executable(pid) == meter.kind.rawValue
    else { return .failure(.changed) }
    let shared = table.contains { $0.parentPID == pid || ($0.groupID == pid && $0.pid != pid) }
    guard meter.permits(process, user: user, isolated: isolated(pid), dependencies: shared)
    else { return .failure(.dependency) }
    return .success(MeterReading(identity: identity, process: process.key))
  }

  static func permits(_ sample: Sample, key: ProcessRecord.Key?, label: String, now: Date) -> Bool {
    guard sample.hasReadKept, (0...6).contains(now.timeIntervalSince(sample.takenAt)),
      !sample.profiles.isEmpty,
      sample.facts.sockets != nil
    else { return false }
    guard let key else { return true }
    guard let profile = sample.profiles.first(where: { $0.id == key }),
      profile.evidence == nil, !profile.isKept, !profile.isSlowed,
      profile.belonging == .backgroundItem(label) || profile.belonging == .macOS,
      profile.peers?.isEmpty == true, profile.ports.isEmpty,
      sample.observation.inventory.unattributed.contains(where: { $0.key == key })
    else { return false }
    return true
  }

  static func send(_ action: BackgroundAction, label: String, reading: MeterReading) -> Bool {
    guard !restricted, reading.identity.user == getuid() else { return false }
    switch action {
    case .stop:
      guard let key = reading.process, executable(key.pid) == reading.identity.meter.kind.rawValue
      else { return false }
      return Signals().send(SIGTERM, to: key)
    case .start:
      guard reading.process == nil else { return false }
      return MeterStart.request(label, user: reading.identity.user)
    case .restart: return false
    }
  }

  private static func executable(_ pid: Int32) -> String? {
    var bytes = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let length = proc_pidpath(pid, &bytes, UInt32(bytes.count))
    guard length > 0 else { return nil }
    return String(decoding: bytes.prefix(Int(length)), as: UTF8.self)
  }

  /// Require only standard streams going to the null device. This also excludes pipes, channels,
  /// remote connections, listeners and descriptor kinds we don't understand.
  private static func isolated(_ pid: Int32) -> Bool {
    var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: 4)
    let used = descriptors.withUnsafeMutableBytes {
      proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))
    }
    guard used == 3 * MemoryLayout<proc_fdinfo>.stride,
      Set(descriptors.prefix(3).map(\.proc_fd)) == [0, 1, 2]
    else { return false }
    for descriptor in descriptors.prefix(3) {
      var info = vnode_fdinfowithpath()
      let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
      guard descriptor.proc_fdtype == UInt32(PROX_FDTYPE_VNODE),
        proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, size) == size,
        withUnsafeBytes(
          of: info.pvip.vip_path, { $0.prefix { $0 != 0 }.elementsEqual("/dev/null".utf8) })
      else { return false }
    }
    return true
  }
}
