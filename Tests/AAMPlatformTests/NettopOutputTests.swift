import AAMCore
import AAMPlatform
import Testing

struct NettopOutputTests {
  // Synthetic output in the shape of: nettop -L 1 -m tcp -n -x
  let output = """
    time,,interface,state,bytes_in,bytes_out,rx_dupe,rx_ooo,re-tx,rtt_avg,rcvsize,tx_win,arch,
    10:00:00.000001,launchd.1,,,0,0,0,0,0,,,,,
    10:00:00.000002,tcp4 *:22<->*:*,,Listen,,,,,,,,,so,
    10:00:00.000003,tcp6 *.22<->*.*,,Listen,,,,,,,,,so,
    10:00:00.000004,com.example.sync.210,,,90,80,0,0,0,,,,,
    10:00:00.000005,tcp4 127.0.0.1:5432<->*:*,lo0,Listen,,,,,,,,,so,
    10:00:00.000006,tcp4 127.0.0.1:5432<->127.0.0.1:50001,lo0,Established,90,80,0,0,0,1.00 ms,9,9,so,
    10:00:00.000007,Some App.3021,,,0,0,0,0,0,,,,,
    10:00:00.000008,tcp6 ::1.8080<->*.*,lo0,Listen,,,,,,,,,so,
    10:00:00.000009,tcp6 fe80::1c2d:3eff:fe4f:5a6b%en0.9000<->*.*,en0,Listen,,,,,,,,,so,

    """
  /// What it says about ports that are listened on.
  let listeners = [
    ForeignListener(pid: 1, name: "launchd", port: 22, reach: .network),
    ForeignListener(pid: 210, name: "com.example.sync", port: 5432, reach: .thisMac),
    ForeignListener(pid: 3021, name: "Some App", port: 8080, reach: .thisMac),
    ForeignListener(pid: 3021, name: "Some App", port: 9000, reach: .network),
  ]
  var header: String { String(output.prefix { $0 != "\n" }) }

  @Test func `every port that is listened on is read, with its reach and whose it is`() {
    #expect(NettopOutput.parse(output) == listeners)
  }

  @Test func `a port open on both versions of the internet protocol is one, with the wider reach`()
  {
    let output = """
      \(header)
      10:00:00.000001,tool.40,,,0,0,0,0,0,,,,,
      10:00:00.000002,tcp6 *.3000<->*.*,,Listen,,,,,,,,,so,
      10:00:00.000003,tcp4 127.0.0.1:3000<->*:*,lo0,Listen,,,,,,,,,so,
      """

    #expect(
      NettopOutput.parse(output) == [
        ForeignListener(pid: 40, name: "tool", port: 3000, reach: .network)
      ])
  }

  /// A program may be called anything, and its name is printed as it is. Some of these pass for the
  /// end of a row, for more columns, for a socket or for the time that a row begins with.
  @Test(arguments: [
    "Example, Inc", "a,,b", ",,,", "two\nlines", "\n\nthree", "last\n", "old\r\nway", "a<->b",
    "tcp6 ::.5<->::1", "1.2", "", "\u{301}accent", "number\u{600}", "\n10:00:00",
    "\n10:00:00.00000",
  ])
  func `a program is read whatever its name is, and so is what comes after it`(name: String) {
    // No process has a longer identifier.
    let output = """
      \(header)
      10:00:00.000001,tool.40,,,0,0,0,0,0,,,,,
      10:00:00.000002,tcp4 *:3000<->*:*,,Listen,,,,,,,,,so,
      10:00:00.000003,\(name).99999,,,0,0,0,0,0,,,,,
      10:00:00.000004,tcp4 *:4000<->*:*,,Listen,,,,,,,,,so,
      10:00:00.000005,other.41,,,0,0,0,0,0,,,,,
      10:00:00.000006,tcp4 *:5000<->*:*,,Listen,,,,,,,,,so,
      """

    #expect(
      NettopOutput.parse(output) == [
        ForeignListener(pid: 40, name: "tool", port: 3000, reach: .network),
        ForeignListener(pid: 99_999, name: name, port: 4000, reach: .network),
        ForeignListener(pid: 41, name: "other", port: 5000, reach: .network),
      ])
  }

  @Test func `when nobody listens, the list is empty`() {
    let output = """
      \(header)
      10:00:00.000001,tool.40,,,90,80,0,0,0,,,,,
      10:00:00.000002,tcp4 192.0.2.7:50001<->192.0.2.9:443,en0,Established,90,80,0,0,0,,,,so,
      """

    #expect(NettopOutput.parse(output) == [])
  }

  @Test(arguments: [
    "", "nettop: something went wrong\n", "time,,interface,bytes_in\n",
    // Nobody knows where a row begins when the time is written in another way.
    "time,,interface,state,\n10:00,tool.40,,,\n10:00,tcp4 *:80<->*:*,,Listen,\n",
  ])
  func `what does not look like its output is no empty list`(output: String) {
    #expect(NettopOutput.parse(output) == nil)
  }

  @Test(arguments: [
    // These were cut off, and the second one could pass for a process with the identifier 80.
    "10:00:00.000010,tcp4 *:80<->*:*", "10:00:00.000010,tcp6 ::1.80",
    "10:00:00.000010,other.40", "10:00:00.000010", "10:00:00.000010,",
    // Neither of these belongs to the row before, of a port or of a program.
    "something went wrong",
    "10:00:00.000010,other.40,,,0,0,0,0,0,,,,,\nsomething went wrong",
    "10:00:00.000010,other.40,,,0,0,0,0,0,,,,,\n10:00,tcp4 *:80<->*:*,,Listen,,,,,,,,,so,",
    "10:00:00.000010,other.40,,,0,0,0,0,0,,,,,\n10:00,tcp4 *:80<->*:*,,Closed,,,,,,,,,so,",
    "10:00:00.000010,no identifier,,,0,0,0,0,0,,,,,",
    "10:00:00.000010,tcp4 *:http<->*:*,,Listen,,,,,,,,,so,",
    "10:00:00.000010,tcp4 localhost:3000<->*:*,,Listen,,,,,,,,,so,",
  ])
  func `with a row that is not understood nobody knows which ports are taken`(row: String) {
    // It may be about a port. Left out, that one would pass for a free one.
    #expect(NettopOutput.parse(output + row + "\n") == nil)
  }
}
