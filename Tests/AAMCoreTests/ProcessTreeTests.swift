import AAMCore
import Testing

struct ProcessTreeTests {
  let tree = ProcessTree([
    .make(10, parent: 1),
    .make(11, parent: 10),
    .make(12, parent: 11),
    .make(13, parent: 10),
    .make(20, parent: 1),
  ])

  @Test func `descendants cover every generation below the root`() {
    #expect(tree.descendants(of: 10).map(\.pid).sorted() == [11, 12, 13])
  }

  @Test func `descendants of a leaf or an unknown process are empty`() {
    #expect(tree.descendants(of: 12).isEmpty)
    #expect(tree.descendants(of: 999).isEmpty)
  }

  @Test func `ancestors are listed nearest first and stop where the snapshot ends`() {
    #expect(tree.ancestors(of: 12).map(\.pid) == [11, 10])
  }

  @Test func `a process that claims to be its own parent does not loop forever`() {
    let looping = ProcessTree([.make(5, parent: 5), .make(6, parent: 5)])

    #expect(looping.descendants(of: 5).map(\.pid) == [6])
    #expect(looping.ancestors(of: 6).map(\.pid) == [5])
  }

  @Test func `children are listed in the order of the snapshot`() {
    #expect(tree.children(of: 10).map(\.pid) == [11, 13])
    #expect(tree.children(of: 1).map(\.pid) == [10, 20])
    #expect(tree.children(of: 12).isEmpty)
  }

  /// macOS lists nothing twice. If it ever did, everybody would have to go by the same one.
  @Test func `of two processes with one identifier the first counts`() {
    let first = ProcessRecord.make(11, parent: 10, path: "/opt/bin/first")
    let second = ProcessRecord.make(11, parent: 10, path: "/opt/bin/second")
    let tree = ProcessTree([.make(10, parent: 1), first, second])

    #expect(tree.process(11) == first)
    #expect(tree.descendants(of: 10) == [first])
  }

  @Test func `a process is found by its identifier`() {
    #expect(tree.process(13)?.parentPID == 10)
    #expect(tree.process(999) == nil)
  }

  @Test func `a process has a parent as far as the snapshot reaches`() {
    #expect(tree.parent(of: 12)?.pid == 11)
    #expect(tree.parent(of: 10) == nil)
    #expect(tree.parent(of: 999) == nil)
    #expect(ProcessTree([.make(5, parent: 5)]).parent(of: 5) == nil)
  }

  // MARK: Engines

  /// A window that started an engine, which has something running for somebody else.
  let window = ProcessRecord.make(10)
  let tool = ProcessRecord.make(11, parent: 10)
  let engine = ProcessRecord.make(20, parent: 10)
  let served = ProcessRecord.make(21, parent: 20)
  let below = ProcessRecord.make(22, parent: 21)

  @Test func `an engine does not hang below what started it`() {
    let tree = ProcessTree([window, tool, engine, served, below], engines: [20])

    #expect(tree.children(of: 10).map(\.pid) == [11])
    #expect(tree.descendants(of: 10).map(\.pid) == [11])
    #expect(tree.parent(of: 20) == nil)
    #expect(tree.ancestors(of: 20).isEmpty)
    #expect(tree.ancestors(of: 22).map(\.pid) == [21, 20])
    // The process itself says as before who started it.
    #expect(tree.process(20)?.parentPID == 10)
  }

  @Test func `everything an engine runs hangs below it`() {
    let tree = ProcessTree([window, tool, engine, served, below], engines: [20])

    #expect(tree.children(of: 20).map(\.pid) == [21])
    #expect(tree.descendants(of: 20).map(\.pid).sorted() == [21, 22])
  }

  @Test func `an engine inside another one is on its own`() {
    let tree = ProcessTree([window, tool, engine, served, below], engines: [20, 22])

    #expect(tree.descendants(of: 20).map(\.pid) == [21])
    #expect(tree.ancestors(of: 22).isEmpty)
  }

  // MARK: Other parents

  @Test func `a process hangs below the one it was given instead of the one that started it`() {
    let machine = ProcessRecord.make(30, parent: 10)
    let tree = ProcessTree([window, tool, machine], parents: [30: 11])

    #expect(tree.children(of: 10).map(\.pid) == [11])
    #expect(tree.children(of: 11).map(\.pid) == [30])
    #expect(tree.parent(of: 30)?.pid == 11)
    #expect(tree.ancestors(of: 30).map(\.pid) == [11, 10])
  }

  @Test func `an engine is cut off whatever parent it was given`() {
    let tree = ProcessTree([window, tool, engine], engines: [20], parents: [20: 11])

    #expect(tree.parent(of: 20) == nil)
    #expect(tree.descendants(of: 10).map(\.pid) == [11])
  }

  @Test func `processes given to each other do not loop forever`() {
    let tree = ProcessTree([window, tool], parents: [10: 11])

    #expect(tree.descendants(of: 10).map(\.pid) == [11])
    #expect(tree.ancestors(of: 10).map(\.pid) == [11])
    #expect(tree.starters(of: 10).map(\.pid) == [11])
  }

  @Test func `a process that was given to one that is gone stays where it was`() {
    let machine = ProcessRecord.make(30, parent: 10)
    let tree = ProcessTree([window, tool, machine], parents: [30: 99])

    #expect(tree.parent(of: 30)?.pid == 10)
    #expect(tree.descendants(of: 10).map(\.pid).sorted() == [11, 30])
  }

  // MARK: Who started it

  @Test func `who started something is told across an engine and the parent it was given`() {
    let holder = ProcessRecord.make(40, parent: 21)
    let machine = ProcessRecord.make(41)
    let tree = ProcessTree(
      [window, tool, engine, served, below, holder, machine], engines: [20], parents: [41: 40])

    #expect(tree.starters(of: 22).map(\.pid) == [21, 20, 10])
    #expect(tree.starters(of: 41).map(\.pid) == [40, 21, 20, 10])
    #expect(tree.starters(of: 10).isEmpty)
    #expect(tree.starters(of: 999).isEmpty)
  }
}
