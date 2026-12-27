import AAMPlatform
import Testing

struct LaunchctlOutputTests {
  // Synthetic output in the shape of: launchctl list
  let output = """
    PID\tStatus\tLabel
    -\t0\tcom.example.waiting
    501\t0\tcom.example.sync
    -\t78\tcom.example.broken
    -\t-9\tcom.example.ended by force

    """

  @Test func `every item is read with its process and with how it ended the last time`() {
    let listing = LaunchctlOutput.parse(output)

    #expect(listing?.labelByPID == [501: "com.example.sync"])
    #expect(
      listing?.lastExit == [
        "com.example.waiting": 0, "com.example.sync": 0, "com.example.broken": 78,
        "com.example.ended by force": -9,
      ])
  }

  @Test func `an application somebody opened is no item`() {
    let listing = LaunchctlOutput.parse(
      output + "640\t-15\tapplication.com.example.browser.1234.5678\n")

    #expect(listing?.labelByPID == [501: "com.example.sync"])
    #expect(listing?.lastExit.count == 4)
  }

  @Test(arguments: [
    "", "\n", "Could not find domain for port\n",
    // launchd always has something to run, so an empty list is no answer either.
    "PID\tStatus\tLabel\n",
    // Another order may mean anything.
    "Label\tPID\tStatus\ncom.example.sync\t501\t0\n",
  ])
  func `what does not look like its output is no empty list`(output: String) {
    #expect(LaunchctlOutput.parse(output) == nil)
  }

  @Test(arguments: [
    "502\t0", "502", "x502\t0\tcom.example.other", "\t0\tcom.example.other",
    "502\tnone\tcom.example.other", "502 0 com.example.other",
    "640\tnone\tapplication.com.example.browser.1234.5678",
  ])
  func `with a row that is not understood nobody knows what launchd runs`(row: String) {
    // Left out, the process in it would pass for one that nobody keeps an eye on.
    #expect(LaunchctlOutput.parse(output + row + "\n") == nil)
  }
}
