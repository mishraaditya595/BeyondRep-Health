import SwiftUI
import WidgetKit

/// Muscle recovery (medium): up to 6 groups in two columns, a load bar or "Recovered" each; the
/// footer always reads "Estimated recovery". Training data, visible on a locked device.
struct RecoveryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "recovery", provider: SnapshotProvider()) { entry in
            RecoveryView(entry: entry)
        }
        .configurationDisplayName("Muscle recovery")
        .description("Estimated muscle recovery from recent training")
        .supportedFamilies([.systemMedium])
    }
}

struct RecoveryView: View {
    let entry: SnapshotEntry

    var body: some View {
        CardView(WidgetContent.recovery(entry.inputs)) { recovery in
            if let empty = recovery.empty {
                CardLabel(WidgetUI.text(WidgetText(res: .labelRecovery)))
                StateMessage(WidgetUI.text(empty))
            } else {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(0..<min(3, recovery.rows.count), id: \.self) { index in
                            RecoveryLine(row: recovery.rows[index], colour: recovery.colour)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(3..<max(3, recovery.rows.count), id: \.self) { index in
                            RecoveryLine(row: recovery.rows[index], colour: recovery.colour)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

struct RecoveryLine: View {
    let row: RecoveryRow
    let colour: MetricColour

    var body: some View {
        HStack(spacing: 4) {
            Text(row.group)
                .font(WidgetFonts.secondary)
                .foregroundStyle(WidgetColors.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if row.recovered {
                SecondaryLine(WidgetUI.text(WidgetText(res: .recovered)))
            } else {
                LoadBar(fraction: row.loadFraction, colour: colour, width: 36)
            }
        }
    }
}
