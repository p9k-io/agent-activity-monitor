import Foundation
import Testing

@testable import AAMCore

/// In which order the ports stand when a person clicks a column.
struct PortOrderTests {
  typealias Scene = VerdictScene
  typealias Column = PortOrder.Column

  static func ports(
    _ order: PortOrder, in scene: VerdictScene = PortScene.mac, now: Date = Scene.now
  ) -> [UInt16] {
    PortScene.list(scene).taken.map { PortRow($0, ownUser: 501, now: now) }
      .shuffled().sorted(using: order).map(\.id.port)
  }

  static let columns: [(Column, first: [UInt16], turned: [UInt16])] = [
    (
      .port, [631, 3283, 4096, 5173, 5432, 5433, 8080], [8080, 5433, 5432, 5173, 4096, 3283, 631]
    ),
    (
      .program, [8080, 5432, 631, 3283, 4096, 5433, 5173],
      [5173, 5433, 4096, 3283, 631, 5432, 8080]
    ),
    // Two belong to macOS, and they stay in the order of their ports. Of one nobody knows, and that
    // is not what a person looks for.
    (
      .belongsTo, [5432, 8080, 5173, 631, 3283, 4096, 5433],
      [4096, 631, 3283, 5173, 8080, 5432, 5433]
    ),
    (
      .reach, [631, 4096, 8080, 3283, 5173, 5432, 5433], [3283, 5173, 5432, 5433, 631, 4096, 8080]
    ),
    (
      .connected, [5173, 3283, 4096, 8080, 631, 5432, 5433],
      [3283, 4096, 8080, 5173, 631, 5432, 5433]
    ),
    (.idle, [4096, 8080, 5173, 631, 3283, 5432, 5433], [5173, 4096, 8080, 631, 3283, 5432, 5433]),
    (.pid, [5173, 4096, 8080, 3283, 631, 5432, 5433], [5433, 5432, 631, 3283, 8080, 4096, 5173]),
  ]

  @Test(arguments: columns)
  func `a click sorts by a column, another one turns it around, and what is alike goes by port`(
    column: Column, first: [UInt16], turned: [UInt16]
  ) {
    var order = PortOrder(by: column)
    #expect(Self.ports(order) == first)

    order.order = order.order == .forward ? .reverse : .forward
    #expect(Self.ports(order) == turned)
  }

  @Test func `every column can be sorted by`() {
    #expect(Self.columns.map(\.0) == Column.allCases)
  }

  /// Two that hold the same port are the same in every column but the last, and never trade places.
  @Test(arguments: Column.allCases)
  func `two that hold one port keep their order`(column: Column) {
    let scene = VerdictScene(
      processes: [400, 401, 402].map { .make($0, path: "/opt/bin/example", user: 502) },
      foreign: [402, 400, 401].map {
        ForeignListener(pid: $0, name: "example", port: 5000, reach: .thisMac)
      })
    let rows = PortScene.list(scene).taken.map { PortRow($0, ownUser: 501, now: Scene.now) }

    #expect(rows.shuffled().sorted(using: PortOrder(by: column)).map(\.id.pid) == [400, 401, 402])
  }

  /// One of them shows another minute half a minute before the other one does. If the minutes were
  /// compared, the two would trade places twice in each.
  @Test func `processes that do nothing stay where they are while the time goes by`() {
    let scene = PortScene.mac.with {
      $0.idle[310] = .idle(since: Scene.ago(minutes: 20.5), exactly: true)
      $0.idle[210] = .idle(since: Scene.ago(minutes: 20), exactly: true)
      $0.foreign = []
    }
    let orders = (0..<12).map { step in
      Self.ports(
        PortOrder(by: .idle), in: scene, now: Scene.now.addingTimeInterval(Double(step) * 10))
    }

    #expect(Set(orders) == [[8080, 4096, 5173, 3283]])
  }
}
