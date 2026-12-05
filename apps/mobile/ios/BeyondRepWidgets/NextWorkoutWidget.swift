import SwiftUI
import WidgetKit

/// Next workout: small and medium; Lock Screen rectangular and inline. "Resume" and only that
/// session's title while a session runs. Training values stay visible on a locked device.
struct NextWorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "next_workout", provider: SnapshotProvider()) { entry in
            NextWorkoutView(entry: entry)
        }
        .configurationDisplayName("Next workout")
        .description("The next workout in your program, or the one in progress")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct NextWorkoutView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let content = WidgetContent.nextWorkout(entry.inputs)
        switch family {
        case .accessoryInline:
            InlineLine(kind: .nextWorkout, inputs: entry.inputs, sensitive: false)
        case .accessoryRectangular:
            SessionRectangular(content: content)
        default:
            CardView(content) { session in
                SessionBlock(session: session, wide: family == .systemMedium)
            }
        }
    }
}

/// Label ("Resume" or "Next workout"), title, then position and counts; `wide` joins them with the
/// program title and muscle groups. "Choose a program in BeyondRep" when there is nothing to show.
struct SessionBlock: View {
    let session: NextWorkoutBody
    let wide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            TagText(WidgetUI.text(session.label), colour: session.colour, sensitive: false)
            if let message = session.message {
                StateMessage(WidgetUI.text(message))
            } else {
                if let title = session.title {
                    CardTitle(title)
                }
                if wide {
                    if let line = WidgetUI.joined([session.program, position].compactMap { $0 }) {
                        SecondaryLine(line)
                    }
                    if let line = WidgetUI.joined([counts, session.muscles].compactMap { $0 }) {
                        SecondaryLine(line, droppable: true)
                    }
                } else {
                    if let position = position {
                        SecondaryLine(position)
                    }
                    if let counts = counts {
                        SecondaryLine(counts, droppable: true)
                    }
                }
            }
        }
    }

    private var position: String? { session.position.map { WidgetUI.text($0) } }
    private var counts: String? { session.counts.map { WidgetUI.text($0) } }
}

/// Lock Screen rectangular: workout title, "2 of 4", exercises and sets; "Resume" and the title while
/// a session runs.
struct SessionRectangular: View {
    let content: Content<NextWorkoutBody>

    var body: some View {
        switch content {
        case .noSnapshot:
            NoSnapshotView()
        case let .ready(session, _, link):
            WidgetChrome(link: link, label: WidgetUI.describe(session.contentDescription), background: .clear) {
                VStack(alignment: .leading, spacing: 0) {
                    if let message = session.message {
                        Text(WidgetUI.text(session.label)).font(WidgetFonts.title)
                        Text(WidgetUI.text(message)).font(WidgetFonts.secondary).lineLimit(2)
                    } else if session.resume {
                        Text(WidgetUI.text(session.label)).font(WidgetFonts.title).widgetAccentable()
                        Text(session.title ?? Format.missing).font(WidgetFonts.secondary)
                    } else {
                        Text(session.title ?? Format.missing).font(WidgetFonts.title).widgetAccentable()
                        if let position = session.position {
                            Text(WidgetUI.text(position)).font(WidgetFonts.secondary)
                        }
                        if let counts = session.counts {
                            Text(WidgetUI.text(counts)).font(WidgetFonts.secondary)
                        }
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
