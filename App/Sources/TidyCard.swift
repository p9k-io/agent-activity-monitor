import AAMCore
import AAMPlatform
import SwiftUI

/// Offers what keeps the Mac tidy without anybody thinking of it. It is there until the person has
/// closed it, and nothing is switched on before that.
struct TidyCard: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Keep this Mac tidy")
        .font(.headline)
      VStack(alignment: .leading, spacing: 6) {
        toggle("Clean up leftovers and idle dev servers by itself", .cleanUp)
          .accessibilityIdentifier("tidy.clean-up")
        toggle("Remind me every morning when something can go", .remind)
          .accessibilityIdentifier("tidy.remind")
        toggle("Tell me when this Mac is overloaded", .tellOfOverload)
          .accessibilityIdentifier("tidy.overload")
      }
      HStack {
        Button("Not Now") { close(with: TidyChoice()) }
          .accessibilityIdentifier("tidy.not-now")
        Button("Done") { close(with: model.overview.tidy) }
          .buttonStyle(.borderedProminent)
          .accessibilityIdentifier("tidy.done")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .cardBackground()
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("tidy")
  }

  private func toggle(_ title: LocalizedStringKey, _ offer: TidyChoice.Offer) -> some View {
    Toggle(
      title,
      isOn: Binding(
        get: { model.overview.tidy.isOn(offer, in: model.settings) },
        set: { model.overview.tidy.set(offer, to: $0) })
    )
    .toggleStyle(.checkbox)
  }

  private func close(with choice: TidyChoice) {
    withAnimation { model.settings = model.settings.closingTidyCard(with: choice) }
  }
}
