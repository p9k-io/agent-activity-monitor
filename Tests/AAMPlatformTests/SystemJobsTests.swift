import AAMCore
import CoreFoundation
import Darwin
import Testing

@testable import AAMPlatform

struct SystemJobsTests {
  private func domain(_ jobs: [Any]?) -> LaunchState.Domain? {
    SystemJobs.domain(in: jobs.map { $0 as CFArray })
  }

  private func labels(_ jobs: [Any]?) -> [Int32: String]? { domain(jobs)?.labelByPID }

  @Test func `launchd of this Mac tells what it runs for the whole Mac`() throws {
    let domain = try #require(SystemJobs.domain())
    let labels = domain.labelByPID
    var parents: [Int32: Int32] = [:]
    for pid in labels.keys {
      var info = proc_bsdshortinfo()
      let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
      // One that has ended meanwhile gives nothing.
      if proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size {
        parents[pid] = Int32(bitPattern: info.pbsi_ppid)
      }
    }

    #expect(labels.values.contains("com.apple.opendirectoryd"))
    #expect(parents.count > 50)
    #expect(parents.values.allSatisfy { $0 == 1 })
    // What has never ended has not failed either.
    #expect(Set(labels.values).isSubset(of: domain.lastExit.keys))
  }

  @Test func `only what runs has a process`() {
    #expect(
      labels([
        ["Label": "com.example.api", "PID": 700, "ProgramArguments": ["api", "--key", "hunter2"]],
        ["Label": "com.example.backup", "LastExitStatus": 0],
        ["Label": "com.example.ended", "PID": 0],
      ]) == [700: "com.example.api"])
  }

  /// `launchctl list` tells the same of what runs for a person: a code, or a signal below zero.
  @Test(
    arguments: [
      (0, 0), (256, 1), (78 << 8, 78), (255 << 8, 255), (9, -9), (15, -15),
      // It has left an image of its memory behind.
      (11 | 0x80, -11),
      // It was only stopped, or nobody knows what that is.
      (0x7F, nil), (17 << 8 | 0x7F, nil), (-1, nil), (1 << 20, nil),
    ] as [(Int, Int32?)])
  func `how a job ended is told with its code or with the signal that ended it`(
    status: Int, exit: Int32?
  ) {
    let job: [String: Any] = ["Label": "com.example.backup", "LastExitStatus": status]

    #expect(domain([job]) == LaunchState.Domain(lastExit: exit.map { [job.label: $0] } ?? [:]))
  }

  @Test func `without knowing how a job ended the others are known all the same`() {
    #expect(
      domain([
        ["Label": "com.example.api", "PID": 700, "LastExitStatus": 256],
        ["Label": "com.example.backup", "LastExitStatus": "1"], ["Label": "com.example.sync"],
      ])
        == LaunchState.Domain(
          labelByPID: [700: "com.example.api"], lastExit: ["com.example.api": 1]))
  }

  @Test func `an answer nobody understands is none`() {
    let sound: [String: Any] = ["Label": "com.example.api", "PID": 700]

    #expect(labels([sound]) == [700: "com.example.api"])
    #expect(labels(nil) == nil)
    #expect(labels([]) == nil)
    #expect(labels([sound, ["PID": 701]]) == nil)
    #expect(labels([sound, ["Label": 5, "PID": 701]]) == nil)
    #expect(labels([sound, ["Label": "com.example.sync", "PID": "701"]]) == nil)
    #expect(labels([sound, "com.example.sync"]) == nil)
  }
}

extension [String: Any] {
  fileprivate var label: String { self["Label"] as? String ?? "" }
}
