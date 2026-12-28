import AAMCore
import AAMPlatform
import Foundation
import Synchronization
import Testing

@testable import aam

/// AppKit hears through the run loop of the main thread which applications have an icon in the
/// Dock. `aam` has nobody else who runs it, so without this `aam mcp` would go on with the list it
/// saw first, for as long as it stays open.
@MainActor
struct MainRunLoopTests {
  /// Something that happens on the Mac, of which AppKit hears through the run loop.
  final class News: Sendable {
    private let hasArrived = Mutex(false)

    func happens() {
      hasArrived.withLock { $0 = false }
      RunLoop.main.perform { [self] in hasArrived.withLock { $0 = true } }
    }

    var isKnown: Bool { hasArrived.withLock { $0 } }
  }

  /// Notes at each look whether the news had arrived by then.
  final class NotingSource: ProcessSource {
    let news: News
    private let notes = Mutex<[Bool]>([])

    init(_ news: News) { self.news = news }

    var wasKnown: [Bool] { notes.withLock { $0 } }

    func snapshot() -> Snapshot {
      notes.withLock { $0.append(news.isKnown) }
      // The next look is about what happens after this one.
      news.happens()
      return .of(.make(100, path: "/opt/bin/claude"))
    }
  }

  let news = News()

  @Test(arguments: ["list_sessions", "my_session", "list_stale"])
  func `two requests of an agent in a row each see the Dock as it is by then`(tool: String) {
    let source = NotingSource(news)
    let server = MCPServer(
      name: "test", version: "0",
      tools: MCPTools.tools {
        Monitor(observer: Observer(source: source, adapters: [ClaudeLike()]), store: nil)
      })
    let request =
      #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(tool)","arguments":{}}}"#
    news.happens()

    for _ in 0..<2 {
      #expect(server.reply(to: Data(request.utf8)) != nil)
    }

    #expect(source.wasKnown == [true, true])
  }

  @Test func `whatever a measurement lists sees the Dock as it is by then`() {
    let source = NotingSource(news)
    let monitor = Monitor(observer: Observer(source: source, adapters: []), store: nil)
    news.happens()

    _ = monitor.sample(over: 0)

    #expect(source.wasKnown == [true, true, true])
  }

  @Test func `away from the main thread nobody touches its run loop`() async {
    let source = NotingSource(news)
    news.happens()

    // The main thread is busy with this test, so nothing else runs its loop meanwhile.
    let looked = DispatchSemaphore(value: 0)
    Thread.detachNewThread {
      _ = Monitor(observer: Observer(source: source, adapters: []), store: nil).look()
      looked.signal()
    }
    waitFor(looked)

    #expect(source.wasKnown == [false])
  }

  /// In a function that is not asynchronous, waiting blocks the main thread as it is meant to.
  private func waitFor(_ semaphore: DispatchSemaphore) { semaphore.wait() }
}
