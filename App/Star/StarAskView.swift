import SwiftUI

struct StarAskSlot: View {
  let model: StarAskModel

  var body: some View {
    VStack(spacing: 0) {
      if model.isShown {
        StarAskCard(onDecline: { model.decline() }, onStar: { model.star() })
          .background { PanelGrabArea() }
      }
    }
    .onChange(of: model.isInterrupted) { _, interrupted in
      if interrupted { model.leave() }
    }
  }
}

struct StarAskCard: View {
  let onDecline: () -> Void
  let onStar: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("If you like Thoughts, a star on GitHub helps other people find it.")
        .font(.system(size: 12))
        .foregroundStyle(Color(nsColor: .labelColor))
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      HStack(spacing: 8) {
        Button("No thanks", action: onDecline)
        Button("Star on GitHub", action: onStar)
      }
      .controlSize(.small)
      .frame(maxWidth: .infinity, alignment: .trailing)
    }
    .padding(10)
    .background(Color.primary.opacity(0.06), in: FieldShape())
    .padding(.top, 8)
    .padding(.horizontal, 12)
    .accessibilityElement(children: .contain)
  }
}
