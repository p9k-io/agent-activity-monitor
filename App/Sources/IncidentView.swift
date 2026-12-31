import AAMCore
import SwiftUI

struct IncidentView: View {
  @Environment(AppModel.self) private var model
  let history: HistoryModel
  let reading: HistoryReading
  @State private var when: Date?

  var body: some View {
    let incidents = history.incidents
    VStack(alignment: .leading) {
      HStack {
        Button("Mark stall now") { Task { await model.markStall() } }
          .accessibilityIdentifier("history.mark-stall")
        Button("Mark earlier…") { when = model.mac.now() }
          .popover(isPresented: Binding(get: { when != nil }, set: { if !$0 { when = nil } })) {
            if let date = Binding($when) {
              let now = model.mac.now()
              VStack {
                DatePicker(
                  "Stall", selection: date, in: (now - 30 * 86400)...now,
                  displayedComponents: [.date, .hourAndMinute])
                Stepper("Seconds: \(Calendar.current.component(.second,from:date.wrappedValue))") {
                  date.wrappedValue = min(now, date.wrappedValue + 1)
                } onDecrement: {
                  date.wrappedValue = max(now - 30 * 86400, date.wrappedValue - 1)
                }
                Button("Save mark") {
                  let at = date.wrappedValue
                  when = nil
                  Task { await model.markStall(at: at) }
                }
              }.padding()
            }
          }
        Spacer()
        if incidents.selected != nil {
          Button("All events") { incidents.selected = nil }
        }
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 10) {
          if let event = incidents.selected {
            EventDetail(history: history, event: event, looks: incidents.detail)
              .id(event)
          } else {
            GrowthList(groups: incidents.growing + history.examples)
            Divider()
            Text("Events · \(reading.period.label)").font(.headline)
            Text(
              "Only you can mark a stall. A gap or an overload alone cannot confirm one. Marks last up to 30 days (latest 256)."
            )
            .foregroundStyle(.secondary)
            ForEach(events) { event in
              Button {
                incidents.open(event)
              } label: {
                HStack {
                  Text(event.kind.rawValue)
                  if event.count > 1 { Text("×\(event.count)") }
                  Spacer()
                  Text(event.timeLabel)
                  Image(systemName: "chevron.right")
                }.contentShape(Rectangle())
              }.buttonStyle(.plain)
            }
          }
        }.padding(.trailing, 8)
      }.monospacedDigit()
        .id(incidents.selected)
    }
    .task(id: reading.interval.end) { await model.readStalls() }
  }

  private var events: [HistoryEvent] {
    let incidents = history.incidents
    return reading.load.incidents(
      automatic: incidents.automatic, marks: incidents.marks,
      since: reading.interval.start)
  }
}

private struct GrowthList: View {
  let groups: [GrowingGroup]

  var body: some View {
    Text("Sustained memory growth · last confirmed in the past five minutes").font(.headline)
    Text(
      "At least 256 MiB and 25% over 15 minutes, with three rising five-minute medians. This alone cannot establish a leak. A change of processes starts a new measurement."
    )
    .foregroundStyle(.secondary)
    if groups.isEmpty { Text("No sustained growth detected.") }
    ForEach(groups) { group in
      VStack(alignment: .leading) {
        Text("\(group.owner) · \(group.members) \(group.members == 1 ? "process" : "processes")")
          .bold()
        Text(
          "\(stamp(group.start)) · \(Format.memory(group.first)) → \(stamp(group.end)) · \(Format.memory(group.latest))"
        )
        Text(
          "Five-minute medians: \(group.medians.map { Format.memory($0) }.joined(separator:" → "))")
      }
    }
  }
}

private struct EventDetail: View {
  let history: HistoryModel
  let event: HistoryEvent
  let looks: [IncidentLook]
  @State private var recorded: IncidentReading?
  @State private var failed = false

  var body: some View {
    Text("\(event.kind.rawValue) · \(event.timeLabel)").font(.headline)
      .task {
        recorded = await history.incident(before: event)
        failed = recorded == nil
      }
    if event.count > 1 {
      Text("\(event.count) occurrences since \(stamp(event.at)). Showing the latest.")
    }
    if event.isApproximate {
      Text("Only the minute is known. Showing the 60 seconds before that minute began.")
    } else {
      Text("60 seconds before · \(stamp(event.last-60)) – \(stamp(event.last))")
    }
    if event.kind == .sleep {
      Text(
        "Less time passed while awake than on the clock. A clock adjustment can also cause this.")
    }
    if event.kind == .launch || event.kind == .restart {
      Text("Monitoring starts afresh. Individual looks from the previous run are unavailable.")
    }
    if !looks.isEmpty {
      Text("Available looks · CPU across all cores, leading group CPU per core").bold()
      ForEach(looks) { look in
        VStack(alignment: .leading) {
          Text(stamp(look.id))
          if let mac = look.machine {
            Text(load(mac.cpuPercent, mac.memory.used, mac.readPerSecond + mac.writtenPerSecond))
          } else {
            Text("No whole-Mac reading")
          }
          ForEach(Resource.allCases, id: \.self) { resource in
            if let name = look.leaders[resource] { Text("\(resource.label): \(name)") }
          }
        }
      }
    }
    if let recorded {
      Text("Recorded minutes").bold()
      Text(
        "Partial minutes are possible. Totals can include time outside these 60 seconds. Missing readings do not establish sleep or a stall."
      )
      .foregroundStyle(.secondary)
      if looks.isEmpty { Text("No individual looks remain for this time.") }
      if recorded.minutes.isEmpty { Text("No minute saved for this time.") }
      if let end = recorded.previousEnd, end < recorded.period.start {
        Text("The last earlier recorded minute ended at \(stamp(end)).")
      }
      ForEach(recorded.minutes, id: \.period.start) { minute in
        Text(
          "\(stamp(minute.period.start)) · \(load(minute.cpuPercent,minute.memoryUsed,minute.readPerSecond+minute.writtenPerSecond))"
        )
      }
      if let period = recorded.programs.period {
        Text("Leading programs · \(stamp(period.start)) – \(stamp(period.end))").bold()
        ForEach(Resource.allCases, id: \.self) { resource in
          Text(leader(resource, recorded.programs))
        }
      } else {
        Text("No program readings for this time.")
      }
    } else if failed {
      Text("Could not read History.")
    } else {
      ProgressView()
    }
  }

  private func leader(_ resource: Resource, _ report: ProgramReport) -> String {
    let order: ProgramReport.Order =
      switch resource {
      case .cpu: .cpuTime
      case .memory: .peakMemory
      case .disk: .bytesMoved
      }
    guard let top = report.sorted(by: order).first else { return "No program readings." }
    let amount =
      switch resource {
      case .cpu: Format.cpuTime(top.cpuSeconds)
      case .memory: Format.memory(top.peakMemoryBytes) + " peak"
      case .disk: Format.memory(top.bytesRead &+ top.bytesWritten)
      }
    return "\(resource.label): \(top.program) · \(amount)"
  }

  private func load(_ cpu: Double, _ memory: UInt64, _ disk: Double) -> String {
    "CPU \(Format.cpu(cpu)) · Memory \(Format.memory(memory)) · Disk \(Format.rate(disk))"
  }
}

private func stamp(_ at: Date) -> String { at.formatted(date: .abbreviated, time: .standard) }

extension HistoryEvent {
  fileprivate var timeLabel: String {
    isApproximate ? "Around " + last.formatted(date: .abbreviated, time: .shortened) : stamp(last)
  }
}
