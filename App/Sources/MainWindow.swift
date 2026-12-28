import AAMCore
import SwiftUI

struct MainWindow: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    NavigationSplitView {
      List(MainSection.allCases, selection: $model.section) { section in
        Label(section.rawValue, systemImage: section.symbol)
          .badge(badge(of: section))
          .tag(section)
      }
      .navigationSplitViewColumnWidth(min: 160, ideal: 180)
    } detail: {
      Group {
        switch model.section {
        case .overview: OverviewView()
        case .processes: ProcessesView()
        case .ports: PortsView()
        case .projects: ProjectsView()
        case .cleanup: CleanupView()
        case .requests: RequestsView()
        case .history: HistoryView()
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
    .onAppear { model.watch() }
    .onDisappear { model.unwatch() }
  }

  private var hasNotice: Binding<Bool> {
    Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })
  }

  private func badge(of section: MainSection) -> Int {
    switch section {
    case .cleanup: model.canGo.count
    case .requests: model.pendingRequests.count
    case .overview, .processes, .ports, .projects, .history: 0
    }
  }
}
