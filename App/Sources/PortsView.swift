import SwiftUI

/// The ports that are taken, and by whom.
struct PortsView: View {
  var body: some View {
    ContentUnavailableView("Ports", systemImage: MainSection.ports.symbol)
  }
}
