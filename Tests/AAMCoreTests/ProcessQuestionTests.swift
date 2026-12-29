import Foundation
import Testing

@testable import AAMCore

/// What a person opens and closes in the tree, and how a process comes into view.
struct ProcessQuestionTests {
  typealias Scene = VerdictScene

  /// Opens or closes lines the way a person does: by what they see.
  struct Person {
    let scene: Scene
    var question = ProcessQuestion()

    init(at scene: Scene, looking change: (inout ProcessQuestion) -> Void = { _ in }) {
      self.scene = scene
      change(&question)
    }

    var listing: ProcessListing { scene.listing(for: question) }
    var drawing: [String] { listing.drawing }

    mutating func open(_ pid: Int32, withAllBelow: Bool = false) throws {
      let listing = listing
      question.open(try #require(listing.row(pid)), in: listing, withAllBelow: withAllBelow)
    }

    mutating func close(_ pid: Int32, withAllBelow: Bool = false) throws {
      let listing = listing
      question.close(try #require(listing.row(pid)), in: listing, withAllBelow: withAllBelow)
    }
  }

  // MARK: Opening and closing

  @Test func `a line opens and closes, and what is below keeps its state`() throws {
    var person = Person(at: Scene.checkout)

    try person.open(80)
    try person.open(90)
    #expect(
      person.drawing == ["▾ Example Terminal", "  ▾ zsh", "    ▸ Claude Code Checkout redesign"])
    try person.close(80)
    #expect(person.drawing == ["▸ Example Terminal"])
    try person.open(80)
    #expect(person.drawing.count == 3)
  }

  /// As in the Finder with the Option key.
  @Test func `everything below can be taken along`() throws {
    var person = Person(at: Scene.checkout)

    try person.open(80, withAllBelow: true)
    #expect(
      person.drawing == [
        "▾ Example Terminal", "  ▾ zsh", "    ▾ Claude Code Checkout redesign", "      ▾ vite",
        "          esbuild", "      ▾ vitest", "          worker", "          worker",
      ])
    try person.close(100, withAllBelow: true)
    try person.open(100)
    #expect(person.drawing.suffix(2) == ["      ▸ vite", "      ▸ vitest"])
  }

  @Test func `what a person has opened stays open while everything else changes`() throws {
    var person = Person(at: Scene.checkout)
    try person.open(80, withAllBelow: true)
    // An agent has started something, and the tests have ended.
    let later = Scene.checkout.with { scene in
      scene.processes.removeAll { [220, 221, 222].contains($0.pid) }
      scene.processes.append(.make(230, parent: 100, path: "/opt/bin/gopls"))
      scene.processes.append(.make(231, parent: 230, path: "/opt/bin/worker"))
    }

    #expect(
      later.listing(for: person.question).drawing == [
        "▾ Example Terminal", "  ▾ zsh", "    ▾ Claude Code Checkout redesign", "      ▾ vite",
        "          esbuild", "      ▸ gopls",
      ])
  }

  // MARK: What opens by itself

  @Test func `what a search has opened can be closed, for as long as that search goes on`() throws {
    var person = Person(at: Scene.checkout) { $0.search = "worker" }
    #expect(
      person.drawing == [
        "▾ (Example Terminal)", "  ▾ (zsh)", "    ▾ (Claude Code Checkout redesign)",
        "      ▾ (vitest)", "          worker", "          worker",
      ])

    try person.close(100)
    #expect(person.drawing.last == "    ▸ (Claude Code Checkout redesign)")
    person.question.search = "esbuild"
    #expect(person.drawing.last == "          esbuild")
    person.question.search = "worker"
    try person.open(100)
    #expect(person.drawing.last == "          worker")
  }

  @Test func `without the search the tree is as it was`() throws {
    var person = Person(at: Scene.checkout)
    try person.open(80)
    let before = person.drawing

    person.question.search = "esbuild"
    #expect(person.drawing.count == 5)
    try person.close(80)
    try person.open(80)
    try person.close(90)
    person.question.search = ""

    #expect(person.drawing == before)
  }

  /// The login of a terminal belongs to root, so its line is only there because it leads somewhere.
  @Test func `what leads to the person's own processes can be closed as well`() throws {
    var person = Person(at: ProcessFilterTests.login)
    try person.open(80)
    #expect(person.drawing == ["▾ Example Terminal", "  ▾ (login)", "    ▸ zsh"])

    try person.close(81)
    #expect(person.drawing == ["▾ Example Terminal", "  ▸ (login)"])
    // A search opens it, and afterwards it is closed again.
    person.question.search = "zsh"
    #expect(person.drawing.last == "    ▸ zsh")
    person.question.search = ""
    #expect(person.drawing.last == "  ▸ (login)")
    try person.open(81)
    #expect(person.drawing.count == 3)
    try person.close(80, withAllBelow: true)
    try person.open(80, withAllBelow: true)
    #expect(person.drawing.last == "        (sudo)")
  }

  // MARK: The line above

  @Test func `a line knows which one it stands below`() throws {
    var person = Person(at: Scene.checkout)
    try person.open(80, withAllBelow: true)
    let listing = person.listing
    func above(_ pid: Int32) throws -> Int32? {
      listing.row(above: try #require(listing.row(pid)))?.process.pid
    }

    #expect(try above(211) == 210)
    #expect(try above(220) == 100)
    #expect(try above(222) == 220)
    #expect(try above(80) == nil)
  }

  // MARK: Coming from another section

  /// What a person sees when another section has sent them to a process.
  static func revealing(
    _ pid: Int32, at scene: Scene, looking change: (inout ProcessQuestion) -> Void = { _ in }
  ) -> (question: ProcessQuestion, listing: ProcessListing) {
    var question = ProcessQuestion()
    change(&question)
    let profiler = scene.profiler
    question.reveal(
      scene.key(pid), among: profiler.profiles(), in: scene.reading.tree, offering: profiler.canGo,
      ownUser: 501)
    return (question, scene.listing(for: question))
  }

  @Test func `whatever is above a process opens, and nothing else does`() {
    let (question, listing) = Self.revealing(211, at: Scene.checkout)

    #expect(question.filter == .mine)
    #expect(
      listing.drawing == [
        "▾ Example Terminal", "  ▾ zsh", "    ▾ Claude Code Checkout redesign", "      ▾ vite",
        "          esbuild", "      ▸ vitest",
      ])
  }

  @Test func `a search is over, and a filter that would hide the process as well`() {
    let scene = ProcessFilterTests.login
    let hidden = Self.revealing(301, at: scene) { $0.search = "zsh" }
    let slowed = Self.revealing(82, at: scene) { $0.filter = .slowed }

    #expect(hidden.question.search == "")
    #expect(hidden.question.filter == .all)
    #expect(hidden.listing.row(301) != nil)
    #expect(slowed.question.filter == .all)
    #expect(slowed.listing.row(82) != nil)
  }

  @Test func `a filter that shows the process stays, whatever it shows it for`() {
    let scene = ProcessFilterTests.login
    func filter(_ pid: Int32, _ filter: ProcessFilter, _ layout: ProcessLayout) -> ProcessFilter {
      let (question, listing) = Self.revealing(pid, at: scene) {
        $0.filter = filter
        $0.layout = layout
      }
      #expect(listing.row(pid) != nil)
      return question.filter
    }

    #expect(filter(82, .mine, .tree) == .mine)
    #expect(filter(82, .mine, .list) == .mine)
    // One leads to a shell of the person, and a shell of the person has started the other one.
    #expect(filter(81, .mine, .tree) == .mine)
    #expect(filter(83, .mine, .tree) == .mine)
    // A list has only what was asked for.
    #expect(filter(81, .mine, .list) == .all)
    #expect(filter(83, .mine, .list) == .all)
    #expect(filter(300, .mine, .tree) == .all)
    #expect(filter(82, .canGo, .tree) == .all)
    #expect(filter(82, .slowed, .list) == .all)
  }

  /// It has started nearly everything, but nothing hangs below it in the table.
  @Test func `launchd is no way to anything`() {
    let scene = Scene(processes: [
      .make(1, parent: 0, path: "/sbin/launchd", user: 0), .make(70, path: "/opt/bin/one"),
    ])

    let (question, listing) = Self.revealing(1, at: scene)

    #expect(question.filter == .all)
    #expect(listing.drawing == ["  launchd", "  one"])
  }

  @Test func `what a person has closed opens again for a process below it`() throws {
    var person = Person(at: ProcessFilterTests.login)
    try person.open(80)
    try person.close(81)
    let question = person.question

    let (_, listing) = Self.revealing(82, at: person.scene) { $0 = question }

    #expect(listing.row(82) != nil)
  }

  @Test func `a process that has ended meanwhile changes only the search`() {
    var question = ProcessQuestion()
    question.search = "vite"
    let scene = Scene.checkout
    let profiler = scene.profiler

    question.reveal(
      ProcessRecord.make(999).key, among: profiler.profiles(), in: scene.reading.tree,
      offering: [], ownUser: 501)

    #expect(question == ProcessQuestion())
  }

  @Test func `whoever looks for something from another section looks through everything`() {
    var question = ProcessQuestion()
    question.filter = .slowed

    question.look(for: "vite")

    #expect(question.search == "vite")
    #expect(question.filter == .all)
    #expect(Scene.checkout.listing(for: question).count == 2)
  }

  /// Whoever changes from the list to the tree finds the process they have chosen.
  @Test func `only what is above a process opens when nothing else is to change`() {
    let scene = Scene.checkout
    var question = ProcessQuestion()
    question.search = "esbuild"
    question.openAbove(scene.key(211), in: scene.reading.tree)

    #expect(question.search == "esbuild")
    question.search = ""
    #expect(scene.listing(for: question).row(211) != nil)
  }
}
