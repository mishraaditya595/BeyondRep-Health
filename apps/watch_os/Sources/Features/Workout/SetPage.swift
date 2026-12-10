import SwiftUI
#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

/// Weight and reps (or seconds) side by side. The crown changes the box with
/// the green outline; a tap on the other box moves the outline; one button
/// logs the set.
struct SetPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var recorder: WorkoutRecorder
    let controller: WorkoutController

    @State private var values: SetValues?
    @State private var focus: SetInput.Field = .weight
    @State private var crown: Double = 0
    /// Drops of this set (lighter loads lifted straight after the main reps). `dropFocus` is the index of
    /// the drop the crown edits, or nil for the main weight and reps.
    @State private var drops: [SetDrop] = []
    @State private var dropFocus: Int?
    @State private var rpeSetId: String?
    @State private var showExercises = false
    @Environment(\.isLuminanceReduced) private var dimmed

    private var current: SetPosition? { _ = model.revision; return controller.cursor.current }
    private var unit: String { values?.inputUnit ?? model.inputUnit }
    private var timed: Bool { current?.exercise.kind == "duration" }

    var body: some View {
        // Scrolls so "Log set" stays reachable at large Dynamic Type sizes.
        ScrollView {
            VStack(spacing: 6) {
                topRow
                if let position = current, let values {
                    content(position: position, values: values)
                } else {
                    allDone
                }
            }
            .padding(.horizontal, 6)
        }
        .background(Palette.canvas)
        .focusable()
        .onAppear { reset() }
        .onChange(of: current?.set.setId) { _, _ in reset() }
        .digitalCrownRotation(
            $crown, from: SetInput.range(focus, unit: unit).lowerBound, through: SetInput.range(focus, unit: unit).upperBound,
            by: SetInput.step(focus, unit: unit), sensitivity: .medium, isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .onChange(of: crown) { _, value in
            if let index = dropFocus, drops.indices.contains(index) {
                drops[index] = SetInput.applying(value, to: focus, drop: drops[index], unit: unit)
            } else if let current = values {
                values = SetInput.applying(value, to: focus, values: current)
            }
        }
        .sheet(item: Binding(get: { rpeSetId.map(RpeTarget.init) }, set: { rpeSetId = $0?.id })) { target in
            RpeSheet(
                onChoose: { rpe in
                    model.act { try $0.setRpe(setId: target.id, rpe: rpe) }
                    rpeSetId = nil
                },
                onSkip: { rpeSetId = nil })
        }
        .sheet(isPresented: $showExercises) {
            ExercisesSheet(model: model, controller: controller)
        }
    }

    private var topRow: some View {
        HStack {
            Label(recorder.heartRate.map(String.init) ?? "\u{2014}", systemImage: "heart.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(recorder.heartRate == nil ? Palette.secondary : Palette.heart)
                .accessibilityLabel(recorder.heartRate.map { "Heart rate \($0)" } ?? "Heart rate not available")
            Spacer()
            if !dimmed {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(WatchLook.clock(context.date.timeIntervalSince(controller.startedAt)))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Palette.time)
                }
            }
        }
    }

    private func content(position: SetPosition, values: SetValues) -> some View {
        VStack(spacing: 6) {
            Text(position.exercise.name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
            Text("Set \(position.indexInExercise + 1) of \(position.countInExercise)")
                .font(.caption2)
                .foregroundStyle(Palette.secondary)
            HStack(spacing: 6) {
                if !timed {
                    box(
                        text: Self.weightText(SetInput.value(of: .weight, in: values)), caption: unit,
                        field: .weight,
                        label: "Weight \(Self.weightText(SetInput.value(of: .weight, in: values))) \(unit == "lb" ? "pounds" : "kilograms")")
                    box(
                        text: "\(Int(SetInput.value(of: .reps, in: values)))", caption: "reps", field: .reps,
                        label: "\(Int(SetInput.value(of: .reps, in: values))) reps")
                } else {
                    box(
                        text: "\(Int(SetInput.value(of: .seconds, in: values)))", caption: "sec", field: .seconds,
                        label: "\(Int(SetInput.value(of: .seconds, in: values))) seconds")
                }
            }
            ForEach(drops.indices, id: \.self) { index in
                HStack(spacing: 6) {
                    dropBox(
                        text: Self.weightText(SetInput.value(of: .weight, in: drops[index], unit: unit)),
                        caption: "\u{2193} \(unit)", index: index, field: .weight,
                        label: "Drop \(index + 1) weight \(Self.weightText(SetInput.value(of: .weight, in: drops[index], unit: unit))) \(unit == "lb" ? "pounds" : "kilograms")")
                    dropBox(
                        text: "\(drops[index].reps)", caption: "reps", index: index, field: .reps,
                        label: "Drop \(index + 1) \(drops[index].reps) reps")
                }
            }
            Text("Turn the crown \u{00B7} tap the other box to switch")
                .font(.caption2)
                .foregroundStyle(Palette.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if !timed && values.kind == "working" && drops.count < maxSetDrops {
                Button("+ Drop") { addDrop(values) }
                    .frame(minHeight: 44)
            }
            if let index = dropFocus {
                Button("Remove drop \(index + 1)") {
                    drops.remove(at: index)
                    dropFocus = nil
                    focus = .weight
                    syncCrown()
                }
                .frame(minHeight: 44)
            }
            Button {
                var out = values
                out.drops = drops
                log(out)
            } label: {
                Text("Log set")
                    .font(.footnote.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .primaryAction()
        }
    }

    private func box(text: String, caption: String, field: SetInput.Field, label: String) -> some View {
        Button {
            dropFocus = nil
            focus = field
            syncCrown()
        } label: {
            VStack(spacing: 0) {
                Text(text)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(Palette.ink)
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(Palette.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(dropFocus == nil && focus == field ? Palette.performance : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(dropFocus == nil && focus == field ? .isSelected : [])
    }

    private func dropBox(text: String, caption: String, index: Int, field: SetInput.Field, label: String) -> some View {
        let selected = dropFocus == index && focus == field
        return Button {
            dropFocus = index
            focus = field
            syncCrown()
        } label: {
            VStack(spacing: 0) {
                Text(text)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(Palette.ink)
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(Palette.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? Palette.performance : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func addDrop(_ values: SetValues) {
        drops.append(SetInput.nextDrop(after: drops, values: values))
        dropFocus = drops.count - 1
        focus = .weight
        syncCrown()
    }

    private var allDone: some View {
        VStack(spacing: 6) {
            Text("All planned sets done")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            if let exerciseId = controller.addSetExerciseId {
                Button("Add set") {
                    _ = try? controller.addSet(exerciseId: exerciseId)
                    model.act { _ in }
                }
                .frame(minHeight: 44)
            }
            Button("Exercises") { showExercises = true }
                .frame(minHeight: 44)
        }
    }

    private func log(_ values: SetValues) {
        let setId = values.setId
        model.act { try $0.log(values) }
        // Only offer RPE when the set is stored.
        if controller.state.sets.contains(where: { $0.setId == setId && $0.status == "completed" }) {
            rpeSetId = setId
        }
    }

    private func reset() {
        guard let position = controller.cursor.current else {
            values = nil
            return
        }
        let next = controller.cursor.prefill(for: position, unit: model.inputUnit)
        drops = []
        dropFocus = nil
        values = next
        focus = position.exercise.kind == "duration" ? .seconds : .weight
        syncCrown()
    }

    private func syncCrown() {
        if let index = dropFocus, drops.indices.contains(index) {
            crown = SetInput.value(of: focus, in: drops[index], unit: unit)
        } else if let values {
            crown = SetInput.value(of: focus, in: values)
        }
    }

    static func weightText(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }
}

private struct RpeTarget: Identifiable {
    let id: String
}
