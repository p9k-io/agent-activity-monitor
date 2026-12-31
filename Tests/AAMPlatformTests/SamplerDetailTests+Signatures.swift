import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// Who signed the programs that run.
extension SamplerDetailTests {
  @Test
  func `a later instance invalidates the first instance's signature before either is reported`()
    async
  {
    let path = "/opt/bin/shared"
    let first = ProcessRecord.make(1_000, path: path)
    let second = ProcessRecord.make(1_001, path: path, startedAfter: 5)
    let signatures = DeclaredSignatures()
    let sampler = sampler(
      [(0, [first]), (3, [first]), (6, [first, second])], signatures: signatures)
    _ = await sampler.tick(.signatures)
    await sampler.settle()
    _ = await sampler.tick(.signatures)
    signatures.replace(path)
    let sample = await sampler.tick(.signatures)
    #expect(sample.facts.signatures[path] == nil)
    func check(_ sampler: isolated Sampler) {
      #expect(sampler.builder.signature(of: first) == nil)
      #expect(sampler.builder.signature(of: second) == nil)
    }
    await check(sampler)
    #expect(signatures.timesAsked == 3)
    await sampler.settle()
  }

  @Test func `files are read a few at a time, and each of them once`() async {
    let programs = (0..<50).map { number in
      ProcessRecord.make(1_000 + Int32(number), path: "/opt/bin/tool-\(number)")
    }
    let twice = ProcessRecord.make(2_000, path: "/opt/bin/tool-0")
    let signatures = DeclaredSignatures()
    let sampler = sampler(
      (0..<5).map { (Double($0) * 3, programs + [twice]) }, signatures: signatures)

    var known: [Int] = []
    for _ in 1...5 {
      known.append(await sampler.tick(.signatures).facts.signatures.count)
      await sampler.settle()
    }

    #expect(known == [0, 20, 40, 50, 50])
    // Nobody asks again about those that are known. A look at a file is not free.
    #expect(signatures.timesAsked == 50 + 50 + 30 + 10)
    #expect(signatures.read.count == 50)
    #expect(Set(signatures.read) == Set(programs.map(\.executablePath)))
  }

  @Test func `a file that was replaced is another one only for who has started it since`() async {
    let path = "/opt/bin/tool"
    let first = ProcessRecord.make(1_000, path: path)
    let second = ProcessRecord.make(1_001, path: path, startedAfter: 7)
    let signatures = DeclaredSignatures()
    let sampler = sampler(
      [(0, [first]), (3, [first]), (6, [first]), (9, [first, second]), (12, [first, second])],
      signatures: signatures)

    var known: [Bool] = []
    for look in 1...5 {
      if look == 3 { signatures.replace(path) }
      known.append(await sampler.tick(.signatures).facts.signatures[path] != nil)
      await sampler.settle()
    }

    #expect(known == [false, true, true, false, true])
    #expect(signatures.read == [path, path])
  }

  @Test func `a process that has become that program since has started the new file as well`() async
  {
    let path = "/opt/bin/tool"
    let first = ProcessRecord.make(1_000, path: path)
    let before = ProcessRecord.make(1_001, path: "/bin/zsh")
    let after = ProcessRecord.make(1_001, path: path)
    let signatures = DeclaredSignatures()
    let sampler = sampler(
      [(0, [first, before]), (3, [first, before]), (6, [first, after])], signatures: signatures)

    _ = await sampler.tick(.signatures)
    await sampler.settle()
    let known = await sampler.tick(.signatures)
    signatures.replace(path)
    let later = await sampler.tick(.signatures)

    #expect(known.facts.signatures[path] != nil)
    #expect(later.facts.signatures[path] == nil)
  }

  /// A person has chosen it, and the looks would come to it after all the others.
  @Test func `the file of a process somebody asks about is read at once`() async {
    let programs = (0..<50).map { number in
      ProcessRecord.make(1_000 + Int32(number), path: "/opt/bin/tool-\(number)")
    }
    let signatures = DeclaredSignatures()
    let sampler = sampler([(0, programs), (3, programs)], signatures: signatures)
    _ = await sampler.tick(.signatures)

    let signature = await sampler.signature(of: programs[49])
    let nameOnly = await sampler.signature(of: .make(2_000, path: "tool-0"))
    await sampler.settle()
    let next = await sampler.tick(.signatures)

    #expect(signature == DeclaredSignatures.signature)
    #expect(nameOnly == nil)
    #expect(!signatures.read.contains("tool-0"))
    #expect(next.facts.signatures["/opt/bin/tool-49"] == DeclaredSignatures.signature)
  }
}
