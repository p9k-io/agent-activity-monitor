import AAMCore
import AAMPlatform
import Testing

struct OverviewWebKitTests {
  @Test func `storage conflicts across open and mapped files or within either list are ambiguous`()
  {
    let a = "/Users/demo/Library/WebKit/com.example.viewer/db"
    let b = "/Users/demo/Library/WebKit/com.example.other/db"
    for (open, mapped) in [([a, b], []), ([a], [b]), ([], [a, b]), ([], [])] {
      let files = DeclaredOpenFiles(byPID: [10: open], mapped: [10: mapped])
      #expect(OverviewWebKit.storage(of: 10, files: files) == nil)
    }
    let files = DeclaredOpenFiles(byPID: [10: [a]], mapped: [10: [a + "/more"]])
    #expect(OverviewWebKit.storage(of: 10, files: files) == "com.example.viewer")
  }
}
