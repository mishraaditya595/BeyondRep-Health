import SwiftUI
import WidgetKit

/// Train / Resume (Lock Screen circular only): a dumbbell, or "Resume" while a session runs. Opens
/// the active session or the Train tab.
struct TrainWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "train", provider: SnapshotProvider()) { entry in
            TrainView(entry: entry)
        }
        .configurationDisplayName("Train")
        .description("Opens your next workout, or the one in progress")
        .supportedFamilies([.accessoryCircular])
    }
}

struct TrainView: View {
    let entry: SnapshotEntry

    var body: some View {
        switch WidgetContent.train(entry.inputs) {
        case .noSnapshot:
            NoSnapshotView()
        case let .ready(session, _, link):
            WidgetChrome(link: link, label: WidgetUI.describe(session.contentDescription), background: .clear) {
                ZStack {
                    AccessoryWidgetBackground()
                    if session.resume {
                        Text(WidgetUI.text(session.label))
                            .font(WidgetFonts.tag)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(4)
                            .widgetAccentable()
                    } else {
                        Image(systemName: "dumbbell.fill")
                            .font(.title3)
                            .widgetAccentable()
                    }
                }
            }
        }
    }
}
