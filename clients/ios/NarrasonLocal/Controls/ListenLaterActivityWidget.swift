import ActivityKit
import SwiftUI
import WidgetKit

struct ListenLaterActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ListenLaterActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image("NarrasonMark")
                    .resizable().scaledToFit().frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Narrason").font(.headline)
                    Text(context.state.failureHint ?? context.state.phase.title).font(.subheadline)
                }
                Spacer()
                status(context.state.phase)
            }
            .padding(16)
            .activityBackgroundTint(.black)
            .activitySystemActionForegroundColor(.white)
            .foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text("Narrason").font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    status(context.state.phase)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.failureHint ?? context.state.phase.title)
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image("NarrasonListenLater").resizable().scaledToFit().frame(width: 20, height: 20)
            } compactTrailing: {
                HStack(spacing: 4) {
                    status(context.state.phase)
                    Text(context.state.phase == .saved ? "已保存" : context.state.phase == .failed ? "失败" : "保存中")
                        .font(.caption)
                }
            } minimal: {
                status(context.state.phase)
            }
            .keylineTint(Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255))
        }
    }

    @ViewBuilder
    private func status(_ phase: ListenLaterActivityAttributes.Phase) -> some View {
        if phase == .saving {
            ProgressView().tint(.white)
        } else {
            Image(systemName: phase.symbol)
                .foregroundStyle(phase == .saved ? Color.green : Color.orange)
                .accessibilityLabel(phase.title)
        }
    }
}
