import Foundation
import Testing

@testable import AAMCore

/// What there is to see about the process a person has chosen, and what they can do about it.
struct ProcessInspectionTests {
  typealias Scene = VerdictScene
  typealias Choice = CleanupChoices.Choice

  /// What a person sees about one process.
  static func inspection(
    of pid: Int32, in scene: Scene, cannotRemember: String? = nil, signature: CodeSignature? = nil,
    after last: ProcessInspection? = nil
  ) -> ProcessInspection {
    ProcessInspection(
      of: last?.process ?? scene.key(pid), among: scene.profiler.profiles(),
      by: scene.look.proposer, cannotRemember: cannotRemember, home: "/Users/me",
      signature: signature, after: last)
  }

  // MARK: What can be done

  @Test func `what has started something can end with it or alone`() {
    let choices = Self.inspection(of: 210, in: .checkout).choices

    #expect(choices?.whole.end == Choice("End…"))
    #expect(choices?.endOnlyThis == Choice("End Only This…"))
    #expect(choices?.whole.slowDown == Choice("Slow Down"))
    #expect(choices?.obstacles == [])
  }

  /// Both would end the same.
  @Test func `what has started nothing that runs has only one way to end`() {
    let waiting = Scene.session(
      .working, .make(210, parent: 100, path: "/opt/bin/example"),
      .make(211, parent: 210, path: "example-worker", zombie: true))

    #expect(Self.inspection(of: 211, in: .checkout).choices?.whole.end == Choice("End…"))
    #expect(Self.inspection(of: 211, in: .checkout).choices?.endOnlyThis == nil)
    #expect(Self.inspection(of: 210, in: waiting).choices?.whole.end == Choice("End…"))
    #expect(Self.inspection(of: 210, in: waiting).choices?.endOnlyThis == nil)
  }

  /// Its application is asked to quit, and with that the machine ends.
  @Test func `a virtual machine cannot end alone`() {
    let scene = ProposalOfMachineTests.docker.with {
      $0.processes.append(.make(201, parent: 200, path: "/opt/bin/example-helper"))
    }

    let choices = Self.inspection(of: 200, in: scene).choices

    #expect(choices?.whole.end == Choice("Quit…"))
    #expect(choices?.endOnlyThis == nil)
  }

  @Test func `what has to stay offers nothing, and its Verdict says why`() {
    let scene = Scene(processes: [.make(300, path: "/usr/libexec/exampled", user: 0)])

    let inspection = Self.inspection(of: 300, in: scene)

    #expect(inspection.choices == nil)
    #expect(inspection.profile?.verdict.kind == .leaveIt)
    #expect(inspection.profile?.verdict.reason.isEmpty == false)
    #expect(!inspection.hasEnded)
  }

  @Test func `what cannot be chosen says why, each reason once`() {
    let choices = Self.inspection(
      of: 210, in: .checkout, cannotRemember: "The app cannot open its data."
    ).choices
    let gone = CleanupSubject.process(ProcessRecord.make(999).key, withWhatItStarted: true)
    let twice = ProcessChoices(
      whole: Scene.checkout.look.proposer.choices(for: gone),
      endOnlyThis: Choice("End Only This…", obstacle: "The app runs in it."))

    #expect(choices?.whole.end?.obstacle == nil)
    #expect(choices?.obstacles == ["The app cannot open its data."])
    #expect(twice.whole.end?.obstacle == "It has ended already.")
    #expect(twice.whole.slowDown?.obstacle == "It has ended already.")
    #expect(twice.obstacles == ["It has ended already.", "The app runs in it."])
  }

  @Test func `what is slow already gets its full speed back`() {
    let scene = Scene.checkout.with { $0.slowed = [$0.key(210), $0.key(211)] }

    let choices = Self.inspection(of: 210, in: scene).choices

    #expect(choices?.whole.slowed == [scene.key(210)])
    #expect(choices?.whole.slowDown == nil)
  }

  // MARK: What is told

  @Test func `the facts are those of the look, with short paths and a signature that may come`() {
    let scene = Scene(processes: [.make(200, path: "/Users/me/bin/example", startedAfter: 3600)])

    let facts = Self.inspection(of: 200, in: scene).facts

    #expect(facts.first { $0.label == "File" }?.text == "~/bin/example")
    #expect(facts.first { $0.label == "Signed by" }?.text == "Being read…")
  }

  /// The looks read a few files at a time. Nobody should wait for the one they have chosen.
  @Test func `who signed the program is told as soon as its file was read`() {
    let scene = Scene(processes: [
      .make(200, path: "/opt/bin/example", startedAfter: 3600),
      .make(201, path: "example-worker", startedAfter: 3600),
    ])
    let gone = Scene(processes: [])
    let read = CodeSignature(signer: .localOnly, identifier: nil)

    let before = Self.inspection(of: 200, in: scene)
    let after = Self.inspection(of: 200, in: scene, signature: read)

    #expect(before.needsSignature)
    #expect(!after.needsSignature)
    #expect(after.facts.first { $0.label == "Signed by" }?.text == CodeSigner.localOnly.label)
    // Of that one only the name is known, and the other one has ended.
    #expect(!Self.inspection(of: 201, in: scene).needsSignature)
    #expect(!Self.inspection(of: 200, in: gone, after: before).needsSignature)
  }

  /// A look that began before the file was read does not know it yet.
  @Test func `who signed the program stays on show until a look knows it as well`() {
    let path = "/opt/bin/example"
    let scene = Scene(processes: [
      .make(200, path: path, startedAfter: 3600), .make(201, path: path, startedAfter: 3600),
    ])
    let informed = scene.with {
      $0.signatures = [path: CodeSignature(signer: .apple, identifier: nil)]
    }
    func signer(_ inspection: ProcessInspection) -> CodeSigner? {
      inspection.profile?.signature?.signer
    }

    let read = Self.inspection(
      of: 200, in: scene, signature: CodeSignature(signer: .localOnly, identifier: nil))

    #expect(signer(Self.inspection(of: 200, in: scene, after: read)) == .localOnly)
    #expect(signer(Self.inspection(of: 200, in: informed, after: read)) == .apple)
    // Another process has its own.
    let other = ProcessInspection(
      of: scene.key(201), among: scene.profiler.profiles(), by: scene.look.proposer, after: read)
    #expect(signer(other) == nil)
  }

  static let owners: [(Belonging, String?)] = [
    (
      .session(Scene.gone, title: "Import job", project: Project(root: "/work/alpha")),
      "Import job"
    ),
    (.engine(.openCode), "OpenCode"), (.project(Project(root: "/work/alpha")), "alpha"),
    (.application("Example Browser"), "Example Browser"),
    (.backgroundItem("com.example.sync"), "com.example.sync"),
    (.macOS, nil), (.otherUser(0), nil), (.unknown, nil),
  ]

  /// A search for that finds everything that belongs together.
  @Test(arguments: owners)
  func `whom it belongs to can be looked for`(belonging: Belonging, search: String?) throws {
    let process = ProcessRecord.make(200, path: "/opt/bin/example")
    let profile = ProcessProfile(process, belonging: belonging)
    let facts = profile.facts(among: [profile], in: ProcessTree([process]), now: Scene.now)

    #expect(facts.first?.label == "Belongs to")
    #expect(facts.first?.search == search)
    #expect(facts.dropFirst().allSatisfy { $0.search == nil })
    if let search {
      var question = ProcessQuestion()
      question.look(for: search)
      let listing = ProcessListing(
        of: [profile], in: ProcessTree([process]), for: question, ownUser: 501,
        now: Scene.now)
      #expect(listing.count == 1)
    }
  }

  @Test func `a background item can be switched off in System Settings as well`() {
    let item = Scene(processes: [VerdictRulesTests.example], launch: Scene.item())

    #expect(Self.inspection(of: 200, in: item).profile?.verdict.command != nil)
    #expect(Self.inspection(of: 200, in: item).isInLoginItems)
    #expect(!Self.inspection(of: 210, in: .checkout).isInLoginItems)
  }

  // MARK: When it ends

  @Test func `what was known about a process stays when it ends, and nothing is offered`() {
    let before = Self.inspection(of: 210, in: .checkout)
    let later = Scene.checkout.with { $0.processes.removeAll { $0.pid == 210 } }

    let ended = Self.inspection(of: 210, in: later, after: before)
    let stillEnded = Self.inspection(of: 210, in: later, after: ended)

    #expect(ended.hasEnded)
    #expect(ended.process == before.process)
    #expect(ended.profile == before.profile)
    #expect(ended.facts == before.facts)
    #expect(ended.choices == nil)
    #expect(stillEnded == ended)
  }

  /// The system gives the number of a process that has ended to another one.
  @Test func `another process of the same number is not the one that was chosen`() {
    let before = Self.inspection(of: 210, in: .checkout)
    let later = Scene.checkout.with { scene in
      scene.processes.removeAll { $0.pid == 210 }
      scene.processes.append(.make(210, path: "/opt/bin/other", startedAfter: 499 * 3600))
    }

    let ended = Self.inspection(of: 210, in: later, after: before)

    #expect(ended.hasEnded)
    #expect(ended.profile?.program.name == "vite")
  }

  /// Whoever comes from another section can be too late.
  @Test func `of a process that had ended before anybody saw it nothing is known`() {
    let scene = Scene.checkout
    let other = Self.inspection(of: 211, in: scene)

    let gone = ProcessInspection(
      of: ProcessRecord.make(999).key, among: scene.profiler.profiles(), by: scene.look.proposer,
      after: other)

    #expect(gone.hasEnded)
    #expect(gone.profile == nil)
    #expect(gone.facts == [])
    #expect(gone.choices == nil)
  }
}
