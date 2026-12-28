import SwiftUI

/// Every process, with what can be done about it.
struct ProcessesView: View {
  var body: some View {
    ContentUnavailableView("Processes", systemImage: MainSection.processes.symbol)
  }
}
