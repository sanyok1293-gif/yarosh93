import ActivityKit
import SwiftUI
import WidgetKit

@main
struct MediLingoWidgetBundle: WidgetBundle {
    var body: some Widget { ListeningLiveWidget() }
}

struct ListeningLiveWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ListeningActivity.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 9) {
                    Image(systemName: context.state.running ? "mic.fill" : "stop.fill")
                        .foregroundStyle(.red)
                    Text("MediLingo").font(.headline)
                    Spacer()
                    Text(context.attributes.direction).font(.subheadline.bold())
                }
                Text(context.state.label)
                    .font(.subheadline.weight(.medium))
                if !context.state.latest.isEmpty {
                    Text(context.state.latest)
                        .font(.headline)
                        .lineLimit(4)
                }
                if context.state.running {
                    Text(context.attributes.started, style: .timer)
                        .monospacedDigit()
                        .font(.caption)
                }
            }
            .padding(15)
            .activityBackgroundTint(Color(red: 0.08, green: 0.12, blue: 0.15))
            .activitySystemActionForegroundColor(.white)
            .foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("MediLingo", systemImage: "mic.fill").foregroundStyle(.red)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.attributes.direction).font(.caption.bold())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.latest.isEmpty ? context.state.label : context.state.latest)
                        .font(.subheadline).lineLimit(3)
                }
            } compactLeading: {
                Image(systemName: "mic.fill").foregroundStyle(.red)
            } compactTrailing: {
                Text(context.attributes.direction).font(.caption2.weight(.semibold))
            } minimal: {
                Image(systemName: "mic.fill").foregroundStyle(.red)
            }
        }
    }
}
