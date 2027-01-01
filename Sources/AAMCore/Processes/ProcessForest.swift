/// Which of the processes of one look hang below which, by their places in the list of them all.
struct ProcessForest {
  /// Those with nothing above them, the oldest first.
  private(set) var roots: [Int] = []
  /// What hangs right below each, the oldest first.
  private(set) var children: [[Int]]
  private(set) var parents: [Int?]
  /// All of them, each after the one it hangs below.
  private(set) var downwards: [Int] = []

  init(_ processes: [ProcessRecord], in tree: ProcessTree) {
    children = Array(repeating: [], count: processes.count)
    parents = Array(repeating: nil, count: processes.count)
    downwards.reserveCapacity(processes.count)
    let places = Dictionary(
      processes.indices.lazy.map { (processes[$0].pid, $0) },
      uniquingKeysWith: { first, _ in first }
    )
    for place in processes.indices {
      // launchd and the kernel have started nearly everything, so below them all of it would be
      // one thing.
      if let parent = tree.parent(of: processes[place].pid), parent.pid > 1,
        let above = places[parent.pid]
      {
        parents[place] = above
        children[above].append(place)
      } else {
        roots.append(place)
      }
    }
    var isPlaced = Array(repeating: false, count: processes.count)
    for root in roots { place(below: root, &isPlaced) }
    // What is left hangs below each other in a circle. The oldest of them stands above the others.
    for root in processes.indices where !isPlaced[root] {
      if let above = parents[root] { children[above].removeAll { $0 == root } }
      parents[root] = nil
      roots.append(root)
      place(below: root, &isPlaced)
    }
  }

  private mutating func place(below root: Int, _ isPlaced: inout [Bool]) {
    var pending = [root]
    while let next = pending.popLast() {
      isPlaced[next] = true
      downwards.append(next)
      pending.append(contentsOf: children[next])
    }
  }
}
