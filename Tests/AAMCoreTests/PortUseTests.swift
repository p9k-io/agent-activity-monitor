import AAMCore
import Testing

struct PortUseTests {
  static let onThisMac: [[UInt8]] = [
    [127, 0, 0, 1], [127, 255, 3, 4], ipv6(last: 1),
  ]
  static let onANetwork: [[UInt8]] = [
    [0, 0, 0, 0], [192, 0, 2, 7], [126, 255, 255, 255], [128, 0, 0, 1],
    ipv6(last: 0), ipv6(last: 2), ipv6(first: [0xfe, 0x80], last: 1),
  ]

  static func ipv6(first: [UInt8] = [0, 0], last: UInt8) -> [UInt8] {
    first + [UInt8](repeating: 0, count: 13) + [last]
  }

  @Test(arguments: onThisMac)
  func `a port on an address by which the Mac calls itself is heard on this Mac only`(
    address: [UInt8]
  ) {
    #expect(Reach(address: address) == .thisMac)
  }

  @Test(arguments: onANetwork)
  func `a port on every address, or on one the Mac has in a network, is open to the network`(
    address: [UInt8]
  ) {
    #expect(Reach(address: address) == .network)
  }

  @Test func `a port open on both versions of the internet protocol is one, with the wider reach`()
  {
    let here = Listener(pid: 10, port: 3000, reach: .thisMac)
    let everywhere = Listener(pid: 10, port: 3000, reach: .network)

    #expect(Listener.joined([here, everywhere]) == [everywhere])
    #expect(Listener.joined([everywhere, here]) == [everywhere])
    #expect(Listener.joined([here, here]) == [here])
  }

  @Test func `ports are told apart by their number and by who holds them`() {
    let listeners = [
      Listener(pid: 11, port: 3000, reach: .thisMac),
      Listener(pid: 10, port: 5173, reach: .thisMac),
      Listener(pid: 10, port: 3000, reach: .network),
    ]

    #expect(Listener.joined(listeners) == [listeners[2], listeners[0], listeners[1]])
  }
}
