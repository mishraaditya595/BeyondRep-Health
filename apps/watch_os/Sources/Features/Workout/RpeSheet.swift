import SwiftUI
#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

/// Asked after each logged set. It closes itself after 5 s with no choice.
struct RpeSheet: View {
    let onChoose: (Double) -> Void
    let onSkip: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Text("How hard was it?")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Text("Optional")
                    .font(.caption2)
                    .foregroundStyle(Palette.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2), spacing: 6) {
                    ForEach(EffortChoice.allCases, id: \.self) { choice in
                        Button { onChoose(choice.rpe) } label: {
                            VStack(spacing: 0) {
                                Text(choice.word).font(.footnote.weight(.semibold))
                                Text(choice.hint).font(.caption2).foregroundStyle(Palette.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .accessibilityLabel(choice.spoken)
                    }
                }
                Button("Skip", action: onSkip)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(.horizontal, 6)
        }
        .background(Palette.canvas)
        .task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled { onSkip() }
        }
    }
}

#if DEBUG
#Preview("RPE") {
    RpeSheet(onChoose: { _ in }, onSkip: {})
}
#endif
