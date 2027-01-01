import AAMCore
import AAMPlatform
import Testing

struct DriveTests {
  let builtIn = Drive(location: "Internal", moved: DiskBytes(read: 1_000, written: 2_000))

  @Test func `traffic is what all drives moved together`() {
    let pluggedIn = Drive(location: "External", moved: DiskBytes(read: 30, written: 40))

    #expect(Drive.traffic(of: [builtIn, pluggedIn]) == DiskBytes(read: 1_030, written: 2_040))
  }

  @Test(arguments: ["File", "RAM"])
  func `a disk image or a RAM disk only passes for a drive`(location: String) {
    // An image is a file on a real drive, which counts the same bytes once more.
    let image = Drive(location: location, moved: DiskBytes(read: 500, written: 500))

    #expect(Drive.traffic(of: [builtIn, image]) == builtIn.moved)
  }

  @Test func `a drive that does not say where it is counts as one`() {
    let unplaced = Drive(location: nil, moved: DiskBytes(read: 5, written: 6))

    #expect(Drive.traffic(of: [unplaced]) == unplaced.moved)
  }

  @Test func `when one drive does not tell, nobody knows the sum`() {
    // Without it the sum would drop, and jump by all the drive ever moved a look later.
    let silent = Drive(location: "Internal", moved: nil)
    let silentImage = Drive(location: "File", moved: nil)

    #expect(Drive.traffic(of: [builtIn, silent]) == nil)
    #expect(Drive.traffic(of: [builtIn, silentImage]) == builtIn.moved)
  }
}
