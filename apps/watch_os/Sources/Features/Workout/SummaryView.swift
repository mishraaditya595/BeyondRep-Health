import SwiftUI
#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

struct SummaryView: View {
    @ObservedObject var model: AppModel
    let summary: WorkoutSummary

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("Done").watchTitle()
                Text(summary.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(
                    WatchLook.summaryLines(
                        elapsed: summary.elapsed, sets: summary.sets, averageHeartRate: summary.averageHeartRate),
                    id: \.label
                ) { line in
                    stat(line)
                }
                Text(model.summaryStatus)
                    .font(.caption2)
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Done") { model.dismissSummary() }
                    .primaryAction()
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(.horizontal, 6)
        }
        .background(Palette.canvas)
    }

    private func stat(_ line: StatLine) -> some View {
        HStack {
            Text(line.label).font(.caption2).foregroundStyle(Palette.ink)
            Spacer()
            MetricValueText(value: line.value, unit: line.unit, color: line.color, size: .small)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.spoken)
    }
}
