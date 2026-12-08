import SwiftUI
#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

/// One bar per muscle group for today, filled by how much load it carries.
/// The phone's estimate; it holds no health measurement, so it is not
/// marked privacy sensitive. A missing summary shows the open-the-phone note.
struct RecoveryDetailView: View {
    let groups: [ComplicationSnapshot.Group]?

    private func name(_ group: String) -> String {
        group.replacingOccurrences(of: "_", with: " ").capitalized
    }

    var body: some View {
        if let groups {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(groups, id: \.group) { group in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(name(group.group))
                                    .font(.caption2)
                                    .foregroundStyle(Palette.ink)
                                Spacer(minLength: 4)
                                if group.recovered {
                                    Text("Recovered")
                                        .font(.caption2)
                                        .foregroundStyle(Palette.secondary)
                                }
                            }
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Palette.canvas)
                                    Capsule()
                                        .fill(
                                            FatigueLevel.of(loadMilli: group.loadMilli, recovered: group.recovered)
                                                .map(Palette.fatigue) ?? Palette.secondary)
                                        .frame(width: proxy.size.width * CGFloat(min(1000, max(0, group.loadMilli))) / 1000)
                                }
                            }
                            .frame(height: 6)
                        }
                        .padding(8)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(
                            WatchLook.recoverySpoken(
                                group: name(group.group), loadMilli: group.loadMilli, recovered: group.recovered))
                    }
                    Text("Estimated recovery")
                        .font(.caption2)
                        .foregroundStyle(Palette.secondary)
                }
                .padding(.horizontal, 4)
            }
            .navigationTitle("Muscle recovery")
            .background(Palette.canvas)
        } else {
            NoDataView()
                .navigationTitle("Muscle recovery")
        }
    }
}
