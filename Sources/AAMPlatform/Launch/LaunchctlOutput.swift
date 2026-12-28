/// Reads the output of `launchctl list`.
public enum LaunchctlOutput {
  public struct Listing: Sendable, Equatable {
    /// The label of each item that runs.
    public fileprivate(set) var labelByPID: [Int32: String] = [:]
    /// How each item ended the last time, whether it runs again or not.
    public fileprivate(set) var lastExit: [String: Int32] = [:]
  }

  /// What launchd runs, without the applications a person opened. Nil when there is anything in
  /// the output that is not understood: it may be about a process that launchd runs, which would
  /// then pass for one that nobody keeps an eye on.
  public static func parse(_ output: String) -> Listing? {
    // By bytes, because to Swift a carriage return at the end of a label and the line break behind it
    // are one character, and the next item would become a part of that label.
    let rows = output.utf8.split(separator: UInt8(ascii: "\n")).map(Substring.init)
    guard rows.first == "PID\tStatus\tLabel", rows.count > 1 else { return nil }
    var listing = Listing()
    for row in rows.dropFirst() {
      let columns = row.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
      guard columns.count == 3, let status = Int32(columns[1]) else { return nil }
      let pid = Int32(columns[0])
      guard pid != nil || columns[0] == "-" else { return nil }
      // An open application is listed as `application.`, its identifier and two numbers.
      if columns[2].hasPrefix("application.") { continue }
      let label = String(columns[2])
      listing.lastExit[label] = status
      if let pid { listing.labelByPID[pid] = label }
    }
    return listing
  }
}
