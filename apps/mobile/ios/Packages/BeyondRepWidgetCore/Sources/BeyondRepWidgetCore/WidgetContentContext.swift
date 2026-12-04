import Foundation

extension WidgetContent {
    /// Per-render context: the snapshot, the clock and the derived health and week state.
    struct Ctx {
        let s: Snapshot
        let i: ContentInputs
        let hs: HealthState
        let weekCurrent: Bool

        init?(_ i: ContentInputs) {
            guard let s = i.snapshot else { return nil }
            self.s = s
            self.i = i
            self.hs = WidgetContent.healthState(s, now: i.now)
            self.weekCurrent = WidgetContent.weekCurrent(s, now: i.now, zone: i.zone)
        }

        var locale: Locale { i.locale }

        /// Health values may be shown (connected and not expired).
        var hasValues: Bool { hs == .fresh || hs == .stale }

        func footer() -> Footer? { hs == .expired ? .update : nil }

        func staleNote(shown: Bool) -> WidgetText? {
            guard hs == .stale && shown else { return nil }
            return phrase(.asOf, Format.clock(s.generatedAt, zone: i.zone, uses24h: s.uses24h))
        }

        func healthStat(_ label: TextRes, _ colour: MetricColour, pick: (Health) -> String?) -> Stat {
            var v = Format.missing
            if hasValues, let h = s.health, let picked = pick(h) { v = picked }
            let message = hs == .notConnected ? phrase(.connectHealth) : nil
            return WidgetContent.stat(phrase(label), v, colour, staleNote(shown: v != Format.missing), message)
        }

        func weekStat(_ label: TextRes, _ colour: MetricColour, pick: (Week) -> String?) -> Stat {
            let v = weekCurrent ? (pick(s.training.week) ?? Format.missing) : Format.missing
            return WidgetContent.stat(phrase(label), v, colour, nil, nil)
        }

        // ---- stats -----------------------------------------------------------------------

        func sleepStat() -> Stat {
            healthStat(.labelSleep, .sleep) { Format.duration(minutes: $0.sleep?.asleepMinutes) }
        }

        func stepsStat() -> Stat {
            healthStat(.labelSteps, .activity) { Format.count($0.activity?.steps, locale: locale) }
        }

        func kcalStat() -> Stat {
            healthStat(.labelActiveKcal, .activity) { Format.count($0.activity?.activeKcal, locale: locale) }
        }

        func restingStat() -> Stat {
            healthStat(.labelRestingHr, .heart) { Format.count($0.heart?.restingBpm, locale: locale) }
                .withUnit(phrase(.unitBpm))
        }

        func hrvStat() -> Stat {
            healthStat(.labelHrv, .heart) { Format.count($0.heart?.hrvMs, locale: locale) }
                .withUnit(phrase(.unitMs))
        }

        func weightStat() -> Stat {
            var stat = healthStat(.labelWeight, .body) {
                $0.body.map { Format.weight(kg: $0.weightKg, unit: s.load, locale: locale) }
            }
            let date = hasValues ? s.health?.body?.measuredDate : nil
            guard let date, stat.value != Format.missing else { return stat }
            let detail = valueText(date.monthDay(locale: locale))
            stat.detail = detail
            stat.contentDescription.append(detail)
            return stat
        }

        func volumeStat() -> Stat {
            weekStat(.labelVolume, .training) { Format.volume($0.volume, unit: s.load, locale: locale) }
        }

        func streakStat() -> Stat {
            weekStat(.labelStreak, .training) { Format.count($0.streakWeeks, locale: locale) }
        }

        func workoutsWeekStat() -> Stat {
            weekStat(.labelWorkoutsWeek, .training) { Format.count($0.workoutsDone, locale: locale) }
        }

        func energyStat() -> Stat {
            let e = energyBody()
            return Stat(
                label: phrase(.labelEnergy), value: e.score, colour: .energy, note: e.learning ?? e.staleNote,
                message: e.message, contentDescription: e.contentDescription
            )
        }

        // ---- bodies ----------------------------------------------------------------------

        func energyBody() -> EnergyBody {
            let label = phrase(.labelEnergy)
            let energy = hasValues ? s.health?.energy : nil
            let message = hs == .notConnected ? phrase(.connectHealth) : nil
            let stale = hs == .stale
            switch energy {
            case let .scored(score, band, _, asOfAt)?:
                let word: WidgetText
                switch band {
                case .good: word = phrase(.bandGood)
                case .fair: word = phrase(.bandFair)
                case .low: word = phrase(.bandLow)
                }
                let asOf = Format.clock(asOfAt, zone: i.zone, uses24h: s.uses24h)
                let shownScore = Format.count(score, locale: locale)
                return EnergyBody(
                    score: shownScore, scoreValue: score, band: band, bandText: word, colour: .energy,
                    tagColour: band == .low ? .amber : .energy, asOf: asOf, learning: nil,
                    staleNote: stale ? phrase(.asOf, asOf) : nil, stale: stale, message: nil,
                    contentDescription: [label, valueText(shownScore), word, phrase(.asOf, asOf)]
                )
            case let .learning(daysLeft)?:
                let learning = daysLeft == 1 ? phrase(.dayToLearn) : phrase(.daysToLearn, String(daysLeft))
                return EnergyBody(
                    score: Format.missing, scoreValue: nil, band: nil, bandText: nil, colour: .energy, tagColour: .energy,
                    asOf: nil, learning: learning, staleNote: nil, stale: stale, message: nil,
                    contentDescription: [label, learning]
                )
            case nil:
                return EnergyBody(
                    score: Format.missing, scoreValue: nil, band: nil, bandText: nil, colour: .energy, tagColour: .energy,
                    asOf: nil, learning: nil, staleNote: nil, stale: stale, message: message,
                    contentDescription: WidgetContent.describe(label, Format.missing, nil, message)
                )
            }
        }

        func weekBody() -> WeekBody {
            let w = s.training.week
            let label = phrase(.labelWeekly)
            if !weekCurrent {
                return WeekBody(
                    dots: nil, todayIndex: nil, summary: valueText(Format.missing), trainingTime: Format.missing,
                    colour: .training, contentDescription: [label, phrase(.notAvailable)]
                )
            }
            let summary: WidgetText
            if let target = w.target {
                summary = phrase(.weekOfTarget, Format.count(w.workoutsDone, locale: locale), Format.count(target, locale: locale))
            } else {
                summary = phrase(.weekDone, Format.count(w.workoutsDone, locale: locale))
            }
            let today = LocalDate.of(i.now, zone: i.zone)
            let time = Format.duration(minutes: w.trainingMinutes)
            return WeekBody(
                dots: w.dayCounts, todayIndex: today.epochDay - w.weekStart.epochDay, summary: summary,
                trainingTime: time, colour: .training,
                contentDescription: [label, summary, phrase(.labelTrainingTime), valueText(time)]
            )
        }

        func nextWorkoutBody() -> NextWorkoutBody {
            let active = s.training.activeSession
            let next = s.training.nextWorkout
            let label = active != nil ? phrase(.resume) : phrase(.labelNextWorkout)
            let link: String
            if active != nil {
                link = Links.active()
            } else if let next {
                link = Links.next(planUuid: next.planUuid)
            } else {
                link = Links.train()
            }
            // While a session runs, show only it: never mix in another workout's details.
            let shown = active == nil ? next : nil
            let title = active?.title ?? next?.workoutTitle
            let position = shown.map { phrase(.positionOf, String($0.position), String($0.roundLength)) }
            let counts = shown.map { phrase(.exercisesSets, String($0.exerciseCount), String($0.setCount)) }
            let message = title == nil ? phrase(.chooseProgram) : nil
            var desc = [label]
            if let title { desc.append(valueText(title)) }
            if let position { desc.append(position) }
            if let counts { desc.append(counts) }
            if let message { desc.append(message) }
            let muscles = (shown?.muscleGroups.isEmpty ?? true) ? nil : shown?.muscleGroups.joined(separator: ", ")
            return NextWorkoutBody(
                resume: active != nil, label: label, title: title, program: shown?.programTitle,
                position: position, counts: counts, muscles: muscles, message: message,
                colour: .training, link: link, contentDescription: desc
            )
        }
    }
}
