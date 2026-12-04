import SwiftUI
import WidgetKit

/// Today (medium, large): the session or next workout (its own tap target), energy, last night's
/// sleep and the week. Large adds steps and resting HR. The rest of the widget opens Today. Health
/// and energy values are privacy sensitive; the workout and week stay visible.
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: SnapshotProvider()) { entry in
            TodayView(entry: entry)
        }
        .configurationDisplayName("Today")
        .description("Your next workout, energy, sleep and week")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct TodayView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        CardView(WidgetContent.today(entry.inputs)) { today in
            if family == .systemLarge {
                TodayLarge(today: today)
            } else {
                TodayMedium(today: today)
            }
        }
    }
}

struct TodayMedium: View {
    let today: TodayBody

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                LinkArea(link: today.session.link) {
                    SessionBlock(session: today.session, wide: false)
                }
                SecondaryLine(WidgetUI.text(today.week.summary))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                HealthLines(energy: today.energy, sleep: today.sleep)
                if let dots = today.week.dots {
                    WeekDots(dots: dots, colour: today.week.colour)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct TodayLarge: View {
    let today: TodayBody

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LinkArea(link: today.session.link) {
                SessionBlock(session: today.session, wide: true)
            }
            if let message = today.energy.message {
                StateMessage(WidgetUI.text(message))
            } else {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        CardLabel(WidgetUI.text(WidgetText(res: .labelEnergy)))
                        EnergyBlock(energy: today.energy)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    StatBlock(today.sleep, size: .large, sensitive: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(alignment: .top, spacing: 12) {
                    ForEach(today.extras.indices, id: \.self) { index in
                        StatBlock(today.extras[index], size: .medium, sensitive: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            if let dots = today.week.dots {
                WeekDots(dots: dots, colour: today.week.colour)
            }
            SecondaryLine(WidgetUI.text(today.week.summary))
        }
    }
}

/// Energy score with its band, then sleep, on separate lines; one message when health is not
/// connected.
struct HealthLines: View {
    let energy: EnergyBody
    let sleep: Stat

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let message = energy.message {
                StateMessage(WidgetUI.text(message))
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    MetricValue(energy.score, colour: energy.colour, size: .large, sensitive: true)
                    if let band = energy.bandText {
                        TagText(WidgetUI.text(band), colour: energy.tagColour, sensitive: true)
                    }
                }
                if let learning = energy.learning {
                    SecondaryLine(WidgetUI.text(learning))
                }
                SecondaryLine(WidgetUI.labelled(sleep.label, sleep.value), sensitive: true)
                if let note = energy.staleNote {
                    SecondaryLine(WidgetUI.text(note), droppable: true)
                }
            }
        }
    }
}
