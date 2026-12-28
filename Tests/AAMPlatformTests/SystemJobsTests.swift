import CoreFoundation
import Darwin
import Testing

@testable import AAMPlatform

struct SystemJobsTests {
  private func labels(_ jobs: [Any]?) -> [Int32: String]? {
    SystemJobs.labels(in: jobs.map { $0 as CFArray })
  }

  @Test func `launchd of this Mac tells what it runs for the whole Mac`() throws {
    let labels = try #require(SystemJobs.labels())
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
  }

  @Test func `only what runs has a process`() {
    #expect(
      labels([
        ["Label": "com.example.api", "PID": 700, "ProgramArguments": ["api", "--key", "hunter2"]],
        ["Label": "com.example.backup", "LastExitStatus": 0],
        ["Label": "com.example.ended", "PID": 0],
      ]) == [700: "com.example.api"])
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
