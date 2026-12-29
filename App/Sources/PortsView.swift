import AAMCore
import SwiftUI

/// The ports that are taken, by whom, and which of them can be reached from the network.
struct PortsView: View {
  @State private var ports = PortsModel()
  @FocusState private var isSearching: Bool

  var body: some View {
    PortsContent(ports: ports)
      .searchable(text: $ports.search, placement: .toolbar, prompt: "Port, name or project")
      .searchFocused($isSearching)
      .background {
        Button("Find") { isSearching = true }
          .keyboardShortcut("f")
          .hidden()
        AppKitAccess { $0.nameSearchField("ports.search") }
        PortsFollower(ports: ports)
      }
  }
}

/// Goes on with every look, and shows nothing itself. The section around it is not drawn again
/// then, because that would go through the search field as well.
private struct PortsFollower: View {
  @Environment(AppModel.self) private var model
  let ports: PortsModel

  var body: some View {
    Color.clear
      .onAppear {
        ports.appeared(with: model.sample)
        // The looks so far have not asked about the ports of other users.
        model.windowChanged()
      }
      .onChange(of: model.sample?.takenAt) { ports.follow(model.sample) }
  }
}

/// The table with a line above and one below it, once there is something to show.
private struct PortsContent: View {
  let ports: PortsModel

  var body: some View {
    if let listing = ports.listing {
      VStack(spacing: 0) {
        PortsHeadline(listing: listing)
        Divider()
        PortTable(ports: ports, listing: listing)
        Divider()
        Text(verbatim: listing.foreignText)
          .foregroundStyle(.secondary)
          .modifier(PortsLine())
          .accessibilityIdentifier("ports.others")
      }
    } else {
      Text("Measuring…")
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
}

/// How many ports are taken, and how many of them others can reach.
private struct PortsHeadline: View {
  @Environment(\.colorScheme) private var colorScheme
  let listing: PortListing

  var body: some View {
    Text("\(Text(verbatim: listing.takenText))\(reach)")
      .monospacedDigit()
      .modifier(PortsLine())
      .accessibilityIdentifier("ports.headline")
  }

  private var reach: Text {
    guard let text = listing.reachText else { return Text(verbatim: "") }
    return Text(verbatim: " \(text)")
      .foregroundStyle(listing.isReachable ? Color.reachable(in: colorScheme) : .primary)
  }
}

/// A line above or below the table.
private struct PortsLine: ViewModifier {
  func body(content: Content) -> some View {
    content
      .lineLimit(1)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 16)
      .padding(.vertical, 8)
  }
}

extension Color {
  /// What can be reached from the network. The orange of the system is too light for words on a
  /// light ground.
  static func reachable(in colorScheme: ColorScheme) -> Color {
    colorScheme == .dark ? .orange : .orange.mix(with: .black, by: 0.35)
  }
}
