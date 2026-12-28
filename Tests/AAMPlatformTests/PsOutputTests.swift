import AAMPlatform
import Testing

struct PsOutputTests {
  // Synthetic output in the shape of: ps -axo pid=,rss=,time=
  let output = """
       10   2048   1:02.50
       20      0   0:00.00
       30   4096 1036:01.89
       40    512 2-03:04:05.50
    not a process
    """

  @Test func `each well-formed line gives the facts of one process and the rest is skipped`() {
    #expect(PsOutput.parse(output).keys.sorted() == [10, 20, 30, 40])
  }

  @Test func `memory and CPU time are read`() throws {
    let daemon = try #require(PsOutput.parse(output)[10])

    #expect(daemon.residentBytes == 2048 * 1024)
    #expect(daemon.cpuTime == .milliseconds(62_500))
  }

  @Test func `CPU time of many minutes is read`() throws {
    let app = try #require(PsOutput.parse(output)[30])

    #expect(app.cpuTime == .milliseconds((1036 * 60 + 1) * 1000 + 890))
  }

  @Test func `CPU time that runs into days is read`() throws {
    let veteran = try #require(PsOutput.parse(output)[40])

    // Two days, three hours, four minutes and five and a half seconds.
    #expect(veteran.cpuTime == .milliseconds(183_845_500))
  }
}
