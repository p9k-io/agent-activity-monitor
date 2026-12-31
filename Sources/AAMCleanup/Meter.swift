import AAMCore
import Foundation

/// Keep only the measurement and its interval. Nothing from the argument array is forwarded.
struct Meter: Sendable, Equatable {
  enum Kind: String, Sendable {
    case memory = "/usr/bin/vm_stat"
    case disk = "/usr/sbin/iostat"
  }
  let kind: Kind
  let seconds: Int

  init?(_ words: [String]) {
    guard let first = words.first, let kind = Kind(rawValue: first),
      let last = words.last, let seconds = Int(last), (1...3600).contains(seconds),
      last == String(seconds),
      words == (kind == .memory ? [first, last] : [first, "-w", last])
    else { return nil }
    self.kind = kind
    self.seconds = seconds
  }

  func permits(_ process: ProcessRecord, user: UInt32, isolated: Bool, dependencies: Bool) -> Bool {
    process.pid > 1 && process.parentPID == 1 && process.groupID == process.pid
      && process.userID == user && process.executablePath == kind.rawValue
      && Meter(process.arguments) == self && process.markers.isEmpty && !process.hasTerminal
      && !process.isZombie && !process.isSuspended && !process.ignoresPoliteRequest
      && !process.isListedAsApplication && isolated && !dependencies
  }
}

struct MeterIdentity: Sendable, Equatable {
  let user: UInt32
  let file: String
  let inode: UInt64
  let device: Int32
  let stamp: FileStamp
  let changedSeconds: Int
  let changedNanoseconds: Int
  let meter: Meter
  let runAtLoad: Bool
}

struct MeterReading: Sendable, Equatable {
  let identity: MeterIdentity
  let process: ProcessRecord.Key?
}

struct MeterRegistration {
  let meter: Meter
  let runAtLoad: Bool

  init?(label: String, file: [String: Any], loaded: [String: Any]?, pid: Int32?) {
    let common: Set<String> = [
      "Label", "Program", "ProgramArguments", "LimitLoadToSessionType", "RunAtLoad",
    ]
    guard let loaded, Set(file.keys).isSubset(of: common),
      Set(loaded.keys).isSubset(of: common.union(["PID", "OnDemand", "LastExitStatus"])),
      let words = file["ProgramArguments"] as? [String], let meter = Meter(words),
      loaded["Program"] as? String == meter.kind.rawValue,
      loaded["ProgramArguments"] as? [String] == words,
      loaded["LimitLoadToSessionType"] as? String == "Aqua",
      Self.flag(loaded["OnDemand"]) == true
    else { return nil }
    for fields in [file, loaded] {
      guard fields["Label"] as? String == label,
        fields["Program"] == nil || fields["Program"] as? String == meter.kind.rawValue,
        fields["LimitLoadToSessionType"] == nil
          || fields["LimitLoadToSessionType"] as? String == "Aqua",
        fields["RunAtLoad"] == nil || Self.flag(fields["RunAtLoad"]) != nil
      else { return nil }
    }
    let runAtLoad = Self.flag(file["RunAtLoad"]) ?? false
    guard (Self.flag(loaded["RunAtLoad"]) ?? false) == runAtLoad,
      loaded["LastExitStatus"] == nil || Self.integer(loaded["LastExitStatus"]) != nil
    else { return nil }
    if let pid {
      guard pid > 1, Self.integer(loaded["PID"]) == pid else { return nil }
    } else if loaded["PID"] != nil {
      return nil
    }
    self.meter = meter
    self.runAtLoad = runAtLoad
  }

  private static func flag(_ field: Any?) -> Bool? {
    guard let value = field as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() else {
      return nil
    }
    return value.boolValue
  }

  private static func integer(_ field: Any?) -> Int32? {
    guard let value = field as? NSNumber, CFGetTypeID(value) == CFNumberGetTypeID(),
      !CFNumberIsFloatType(value)
    else { return nil }
    return Int32(value.stringValue)
  }
}

/// The inventory coalesces duplicate labels for display. Check the original rows here.
struct MeterListing {
  let pid: Int32?

  static func supports(_ label: String) -> Bool {
    guard label.utf8.count <= 200, label.wholeMatch(of: /[a-zA-Z0-9][a-zA-Z0-9._-]*/) != nil
    else { return false }
    let name = label.lowercased()
    return !name.hasPrefix("com.apple.") && !name.hasPrefix("application.")
      && ![
        "ssh", "remote", "vnc", "rdp", "vpn", "tailscale", "tunnel", "sharing", "anydesk",
        "teamviewer",
        "rustdesk", "wireguard", "zerotier", "ngrok", "cloudflared", "docker", "podman", "gateway",
        "claude", "codex", "opencode", "mcp", "tmux", "cmux",
      ].contains(where: name.contains)
  }

  init?(_ listing: String, label: String) {
    guard Self.supports(label), listing.hasPrefix("PID\tStatus\tLabel\n") else { return nil }
    var labels = Set<String>()
    var pids = Set<Int32>()
    var found: Int32?
    for row in listing.split(separator: "\n").dropFirst() {
      let columns = row.split(separator: "\t", omittingEmptySubsequences: false)
      guard columns.count == 3, Int32(columns[1]) != nil,
        labels.insert(String(columns[2])).inserted
      else { return nil }
      if columns[0] == "-" { continue }
      guard let pid = Int32(columns[0]), pid > 1, pids.insert(pid).inserted else { return nil }
      if columns[2] == label { found = pid }
    }
    guard labels.contains(label) else { return nil }
    pid = found
  }
}
