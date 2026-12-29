import AAMCore
import SwiftUI

/// Every process, as a tree or a list, and beside it what there is to know and to do about the one
/// that is chosen.
struct ProcessesView: View {
  @Environment(AppModel.self) private var model
  @FocusState private var isSearching: Bool
  /// Whether a person has been here since they have chosen the section. A window that is opened
  /// again has kept its place in the list.
  @State private var hasAppeared = false

  private static let menuOpens = NotificationCenter.default.publisher(
    for: NSMenu.didBeginTrackingNotification)
  private static let menuCloses = NotificationCenter.default.publisher(
    for: NSMenu.didEndTrackingNotification)

  var body: some View {
    @Bindable var processes = model.processes
    VStack(spacing: 0) {
      ProcessesBar(processes: processes)
      Divider()
      ProcessRows(processes: processes, defaults: model.mac.defaults)
    }
    .inspector(isPresented: .constant(true)) {
      ProcessInspector(processes: processes)
        .inspectorColumnWidth(min: 270, ideal: 320, max: 420)
        .interactiveDismissDisabled()
    }
    .searchable(
      text: $processes.question.search, placement: .toolbar, prompt: "Name, project, PID or :3000"
    )
    .searchFocused($isSearching)
    .background {
      Button("Find") { isSearching = true }
        .keyboardShortcut("f")
        .hidden()
      AppKitAccess { $0.nameSearchField("processes.search") }
      ProcessesFollower(processes: processes)
    }
    .onAppear {
      if !hasAppeared { processes.appeared() }
      hasAppeared = true
    }
    .onReceive(Self.menuOpens) { _ in processes.menuOpened() }
    .onReceive(Self.menuCloses) { _ in processes.menuClosed() }
    .modifier(MouseWatch { processes.clicked() })
    .onDisappear { processes.menuClosed() }
  }
}

/// The table, once there is something to show in it.
private struct ProcessRows: View {
  let processes: ProcessesModel
  @State private var columns: ProcessColumns

  /// - Parameter defaults: Where it is kept which columns a person wants to see.
  init(processes: ProcessesModel, defaults: UserDefaults) {
    self.processes = processes
    _columns = State(initialValue: ProcessColumns(in: defaults))
  }

  var body: some View {
    if let listing = processes.listing {
      ProcessTable(processes: processes, listing: listing, columns: columns)
    } else {
      Text("Measuring…")
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
}

/// Keeps what is on show up to date, and shows nothing itself.
///
/// It is asked again with every look. The section around it is not, because then the search field and
/// the inspector would be gone through as well.
private struct ProcessesFollower: View {
  @Environment(AppModel.self) private var model
  let processes: ProcessesModel

  var body: some View {
    Color.clear
      .onChange(of: model.sample?.takenAt, initial: true) {
        processes.follow(model.processesLook)
      }
      .task(id: processes.rowsRequest) { await processes.prepareRows() }
      .task(id: processes.inspectionRequest) { await processes.inspect() }
  }
}

/// Tells when a mouse button goes down, before any view hears of it.
private struct MouseWatch: ViewModifier {
  let action: () -> Void
  @State private var monitor: Any?

  func body(content: Content) -> some View {
    content
      .onAppear {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
          action()
          return $0
        }
      }
      .onDisappear {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
      }
  }
}

/// Chooses which processes are on show and how, and says how many there are.
private struct ProcessesBar: View {
  @Bindable var processes: ProcessesModel

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) {
        filter
        Spacer(minLength: 0)
        ProcessCount(processes: processes, alignment: .trailing)
        layout
      }
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 12) {
          filter
          Spacer(minLength: 0)
          layout
        }
        ProcessCount(processes: processes, alignment: .leading)
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
  }

  private var filter: some View {
    Picker("Filter", selection: $processes.question.filter) {
      ForEach(ProcessFilter.allCases) { Text($0.label) }
    }
    .pickerStyle(.segmented)
    .labelsHidden()
    .fixedSize()
    .accessibilityIdentifier("processes.filter")
  }

  private var layout: some View {
    Picker(
      "Layout",
      selection: Binding(get: { processes.question.layout }, set: { processes.arrange(as: $0) })
    ) {
      ForEach(ProcessLayout.allCases) { Text($0.label) }
    }
    .pickerStyle(.segmented)
    .labelsHidden()
    .fixedSize()
    .accessibilityIdentifier("processes.layout")
  }
}

/// How many processes there are of those a person has asked for, and what they hold.
///
/// It has room for the numbers of a busy Mac whatever they are right now. So they do not decide what
/// fits beside them, and the window is not laid out again when they change.
private struct ProcessCount: View {
  let processes: ProcessesModel
  let alignment: Alignment

  var body: some View {
    Text(verbatim: "9999 processes · 999.99 GB")
      .hidden()
      .overlay(alignment: alignment) {
        Text(verbatim: processes.listing?.countText ?? "")
          .foregroundStyle(.secondary)
          .accessibilityIdentifier("processes.count")
      }
      .monospacedDigit()
      .lineLimit(1)
  }
}
