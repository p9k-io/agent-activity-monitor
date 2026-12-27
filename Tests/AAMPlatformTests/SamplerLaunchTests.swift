import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

struct SamplerLaunchTests {
  /// What the Sampler knows after each of these answers.
  func known(after answers: [LaunchState?]) async -> [LaunchState?] {
    let source = ScriptedSource([.of()])
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: []),
      launchItems: ScriptedLaunchItems(answers), store: nil)
    var known = [await sampler.launch]
    for _ in answers {
      await sampler.readLaunchItems()
      known.append(await sampler.launch)
    }
    return known
  }

  @Test func `when launchd gives no answer the last one stays`() async {
    let first = LaunchState(readAt: epoch, labelByPID: [501: "com.example.sync"])
    let later = LaunchState(readAt: epoch.addingTimeInterval(60))

    #expect(
      await known(after: [first, nil, nil, later, nil]) == [nil, first, first, first, later, later])
  }

  @Test func `as long as launchd has given none nothing is known`() async {
    #expect(await known(after: [nil, nil]) == [nil, nil, nil])
  }
}
