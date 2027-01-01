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

  /// A label is printed as it is. To Swift the end of the first one and the line break behind it are
  /// one character.
  @Test(arguments: ["com.example.other\r", "\u{301}com.example.other"])
  func `an item is read whatever its label is, and so is what comes after it`(label: String) {
    let listing = LaunchctlOutput.parse(output + "502\t1\t\(label)\n503\t0\tcom.example.last\n")

    #expect(
      listing?.labelByPID == [501: "com.example.sync", 502: label, 503: "com.example.last"])
    #expect(listing?.lastExit[label] == 1)
    #expect(listing?.lastExit.count == 6)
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
    // A label of two lines looks the same as a line about something else.
    "502\t0\tcom.example\nother",
  ])
  func `with a row that is not understood nobody knows what launchd runs`(row: String) {
    // Left out, the process in it would pass for one that nobody keeps an eye on.
    #expect(LaunchctlOutput.parse(output + row + "\n") == nil)
  }
}
