import AAMCore
import Testing

struct LaunchItemTests {
  func item(
    _ label: String, isApple: Bool = false, isSystemWide: Bool = false
  ) -> LaunchItem {
    LaunchItem(
      label: label, file: "/folder/item.plist", program: "/opt/bin/sync", isApple: isApple,
      isSystemWide: isSystemWide)
  }

  @Test func `an item of a person is ended and kept from starting again`() {
    #expect(
      item("com.example.sync").stopCommand
        == "launchctl bootout gui/$(id -u)/'com.example.sync'; "
        + "launchctl disable gui/$(id -u)/'com.example.sync'")
  }

  @Test func `for an item of the whole Mac that takes the rights of the administrator`() {
    #expect(
      item("com.example.sync", isSystemWide: true).stopCommand
        == "sudo launchctl bootout system/'com.example.sync'; "
        + "sudo launchctl disable system/'com.example.sync'")
  }

  @Test(arguments: [
    "com.example\n.sync", "com.example.sync\r", "\u{1B}[8mcom.example.sync",
    // It turns around the order in which the rest is shown.
    "com.example.\u{202E}cnys", "com.example\u{2028}.sync",
    // Each shell has its own idea of what these do between two quotation marks.
    "com.example.it's; rm x", "com.example'\u{FE0F}; rm x; '\u{FE0F}", #"com.example\"#,
    // In tcsh the first word of the command becomes a quotation mark, and what follows runs.
    #"com.example!#:0:s,sudo,',:s,\,,; rm x; 'x"#,
  ])
  func `a label that a terminal could take for something else gets no command`(label: String) {
    #expect(item(label).stopCommand == nil)
    #expect(item(label, isSystemWide: true).stopCommand == nil)
  }

  /// `launchctl` ends a name at the first slash. Without anything in front of it, the command would
  /// be about all that runs for the person, and they would be logged out.
  @Test(arguments: [
    "", "/", "/com.example.sync", "//", "com.example/sync", "com.example.sync/", "a\u{D4E}/sync",
  ])
  func `nor does one that launchctl would take for something else`(label: String) {
    #expect(item(label).stopCommand == nil)
    #expect(item(label, isSystemWide: true).stopCommand == nil)
  }

  @Test func `nobody is told how to switch off a part of macOS`() {
    #expect(item("com.apple.example", isApple: true).stopCommand == nil)
    #expect(item("com.apple.example", isApple: true, isSystemWide: true).stopCommand == nil)
  }
}
