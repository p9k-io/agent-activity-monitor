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

  @Test func `a quotation mark in a label does not end the label`() {
    #expect(
      item("com.example.it's; rm x").stopCommand
        == #"launchctl bootout gui/$(id -u)/'com.example.it'\''s; rm x'; "#
        + #"launchctl disable gui/$(id -u)/'com.example.it'\''s; rm x'"#)
  }

  @Test(arguments: [
    "com.example\n.sync", "com.example.sync\r", "\u{1B}[8mcom.example.sync",
    // It turns around the order in which the rest is shown.
    "com.example.\u{202E}cnys", "com.example\u{2028}.sync",
  ])
  func `a label that does not show what it is gets no command`(label: String) {
    #expect(item(label).stopCommand == nil)
    #expect(item(label, isSystemWide: true).stopCommand == nil)
  }

  @Test func `nobody is told how to switch off a part of macOS`() {
    #expect(item("com.apple.example", isApple: true).stopCommand == nil)
    #expect(item("com.apple.example", isApple: true, isSystemWide: true).stopCommand == nil)
  }
}
