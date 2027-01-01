import AAMCore
import AAMPlatform
import AppKit
import Observation

/// What the section Ports shows, and what a person has typed and chosen there. It lives for as long
/// as the section is on show.
@Observable
final class PortsModel {
  /// What one look has found out about the ports.
  private struct Look {
    let list: PortList
    let takenAt: Date
  }

  var search = "" { didSet { prepare() } }
  var order = PortOrder(by: .port) { didSet { prepare() } }
  var selection: PortRow.ID?
  /// Nil until a look has asked who holds a port.
  private(set) var listing: PortListing?

  @ObservationIgnored private var look: Look?
  /// How many looks there have been since the section came on show. The first of them may have begun
  /// before that, when nobody had asked about the ports of other users yet.
  @ObservationIgnored private var looks = 0
  /// The look that waits until the lines may change.
  @ObservationIgnored private var waiting: Task<Void, Never>?

  /// Call when the section comes on show, also with a window that was closed for a while. What it
  /// has shown then stays until there is something new.
  func appeared(with sample: Sample?) {
    looks = 0
    show(sample)
  }

  /// Goes on with another look.
  func follow(_ sample: Sample?) {
    looks += 1
    show(sample)
  }

  private func show(_ sample: Sample?) {
    guard let sample, sample.facts.sockets != nil else { return }
    let list = PortList(facts: sample.facts, profiles: sample.profiles, wasAsked: looks > 1)
    take(Look(list: list, takenAt: sample.takenAt))
  }

  /// Leaves the lines as they are while a mouse button is down: another one would be under the
  /// pointer all of a sudden.
  private func take(_ look: Look) {
    waiting?.cancel()
    waiting = nil
    guard listing != nil, NSEvent.pressedMouseButtons != 0 else {
      self.look = look
      prepare()
      return
    }
    waiting = Task {
      while NSEvent.pressedMouseButtons != 0 {
        guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
      }
      take(look)
    }
  }

  private func prepare() {
    guard let look else { return }
    let listing = PortListing(
      of: look.list, searching: search, sortedBy: order, ownUser: getuid(), now: look.takenAt)
    // Most looks find nothing new, and then the table is left alone.
    if listing != self.listing { self.listing = listing }
  }
}
