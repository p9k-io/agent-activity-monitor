import AAMCore
import SwiftUI

struct MainWindow: View {
  /// What its scene is called, and by that the window as well.
  static let id = "main"

  /// Says so as well when a window was minimized or hidden, which the phase of a scene does not.
  private static let windowsCoveredOrNot = NotificationCenter.default.publisher(
    for: NSWindow.didChangeOcclusionStateNotification)

  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    NavigationSplitView {
      List(MainSection.allCases, selection: $model.section) { section in
        SectionRow(section: section)
          .tag(section)
      }
      .navigationSplitViewColumnWidth(min: 160, ideal: 180)
    } detail: {
      Group {
        switch model.section {
        case .overview: OverviewView()
        case .processes: ProcessesView()
        case .ports: PortsView()
        case .services: ServicesView()
        case .projects: ProjectsView()
        case .cleanup: CleanupView()
        case .requests: RequestsView()
        case .history: HistoryView()
        case .startup: StartupView()
        }
      }
      .navigationTitle(model.section.rawValue)
    }
    .sheet(item: $model.cleanup) { _ in
      CleanupSheet()
    }
    .alert(
      model.notice?.title ?? "", isPresented: hasNotice, presenting: model.notice
    ) { _ in
      Button("OK") {}
        .accessibilityIdentifier("notice.ok")
    } message: { notice in
      Text(verbatim: notice.text)
    }
    // Three tiles beside each other, and the columns of Processes with what is chosen beside them.
    .frame(minWidth: 1000, minHeight: 600)
    .onAppear { model.windowOpened() }
    .onReceive(Self.windowsCoveredOrNot) { notification in
      let window = notification.object as? NSWindow
      if window?.identifier?.rawValue == Self.id { model.windowChanged() }
    }
  }

  private var hasNotice: Binding<Bool> {
    Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })
  }
}

/// A section in the sidebar, with how much waits for the person there. It is a view of its own, so
/// that new data leaves the window around it alone.
private struct SectionRow: View {
  @Environment(AppModel.self) private var model
  let section: MainSection

  var body: some View {
    Label(section.rawValue, systemImage: section.symbol)
      .badge(waiting)
      .accessibilityIdentifier("section.\(section)")
  }

  private var waiting: Int {
    switch section {
    case .cleanup: model.canGo.count
    case .requests: model.pendingRequests.count
    case .overview, .processes, .ports, .projects, .history, .startup, .services: 0
    }
  }
}
