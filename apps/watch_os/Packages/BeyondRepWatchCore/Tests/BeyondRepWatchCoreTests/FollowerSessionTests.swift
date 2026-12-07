import XCTest
@testable import BeyondRepWatchCore

final class FollowerSessionTests: XCTestCase {
    private let keyA = TestMessages.keyA
    private let keyB = TestMessages.keyB
    private let sessionId = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
    private let set1 = "dddddddd-dddd-4ddd-8ddd-dddddddddd01"
    private let set2 = "dddddddd-dddd-4ddd-8ddd-dddddddddd02"
    private let t0 = Date(timeIntervalSince1970: 1_792_000_000)

    private func ids() -> () -> String {
        var n = 0
        return {
            n += 1
            return String(format: "88888888-4444-4444-8444-%012d", n)
        }
    }

    private func session(key: String? = nil) -> FollowerSession {
        FollowerSession(accountKey: key ?? keyA, makeId: ids())
    }

    private func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

    private func phoneState(
        key: String? = nil, at: TimeInterval = 0, id: String? = nil, status: String = "active",
        endReason: String? = nil, sessionId: String? = nil, owner: String = "phone",
        applied: [String] = [], rejected: [[String: String]] = [], restDeadline: TimeInterval? = nil,
        pausedAt: TimeInterval? = nil, pausedSeconds: Int? = nil, set1Status: String = "planned"
    ) -> WatchMessage {
        var body: [String: Any] = [
            "session_id": sessionId ?? self.sessionId, "owner": owner, "status": status,
            "name": "Synthetic push day", "started_at_utc": iso(t0), "last_sequence": 3,
            "exercises": [
                [
                    "exercise_id": "ex-press", "name": "Synthetic press", "kind": "reps",
                    "sets": [
                        set1Status == "completed"
                            ? ["set_id": set1, "position": 0, "kind": "working", "status": "completed",
                               "input_unit": "kg", "reps": 8, "load_grams": 60000] as [String: Any]
                            : ["set_id": set1, "position": 0, "kind": "working", "status": set1Status,
                               "input_unit": "kg", "reps": 8, "load_grams": 60000, "rest_seconds": 75] as [String: Any],
                        ["set_id": set2, "position": 1, "kind": "working", "status": "planned", "input_unit": "lb"],
                    ],
                ] as [String: Any],
                [
                    "exercise_id": "ex-hold", "name": "Synthetic hold", "kind": "duration",
                    "sets": [["set_id": "dddddddd-dddd-4ddd-8ddd-dddddddddd03", "position": 0, "kind": "working",
                              "status": "planned", "input_unit": "kg", "duration_seconds": 30]],
                ] as [String: Any],
            ],
        ]
        if status != "ended" { body["current_set_id"] = set1Status == "completed" ? set2 : set1 }
        if let endReason { body["end_reason"] = endReason }
        if let restDeadline { body["rest_deadline_utc"] = iso(t0.addingTimeInterval(restDeadline)) }
        if let pausedAt { body["paused_at_utc"] = iso(t0.addingTimeInterval(pausedAt)) }
        if let pausedSeconds { body["paused_seconds"] = pausedSeconds }
        if !applied.isEmpty { body["applied_command_ids"] = applied }
        if !rejected.isEmpty { body["rejected_commands"] = rejected }
        return WatchMessage(
            messageId: id ?? String(format: "99999999-3333-4333-8333-%012d", Int(at)),
            sentAtUtc: iso(t0.addingTimeInterval(at)), accountKey: key ?? keyA,
            body: .sessionState(sessionId: sessionId ?? self.sessionId, raw: body))
    }

    private func activityState(at: TimeInterval, distance: Int, status: String = "active") -> WatchMessage {
        var body: [String: Any] = [
            "session_id": sessionId, "owner": "phone", "status": status,
            "name": "Synthetic run", "started_at_utc": iso(t0), "last_sequence": 3,
            "exercises": [],
            "activity": ["kind": "run", "indoor": false, "distance_meters": distance,
                         "moving_seconds": 300, "pace_seconds_per_km": 300] as [String: Any],
        ]
        if status == "ended" { body["end_reason"] = "completed" }
        return WatchMessage(
            messageId: UUID().uuidString.lowercased(), sentAtUtc: iso(t0.addingTimeInterval(at)),
            accountKey: keyA, body: .sessionState(sessionId: sessionId, raw: body))
    }

    func testActivityReadsOwnerMetricsAndRejectsStrengthCommands() throws {
        let follower = session()
        XCTAssertEqual(follower.receive(activityState(at: 15, distance: 1000), now: t0), .accepted)
        let activity = try XCTUnwrap(follower.state?.activity)
        XCTAssertEqual(activity.kind, "run")
        XCTAssertFalse(activity.indoor)
        XCTAssertEqual(activity.distanceMeters, 1000)
        XCTAssertEqual(activity.movingSeconds, 300)
        XCTAssertEqual(activity.paceSecondsPerKm, 300)
        XCTAssertNil(follower.startRest(seconds: 60, now: t0))
        XCTAssertNil(follower.clearRest(now: t0))
        XCTAssertNotNil(follower.pause(now: t0))
    }

    func testActivityLatestWinsAtEqualRevisionAndTerminalCannotReopen() {
        let follower = session()
        XCTAssertEqual(follower.receive(activityState(at: 30, distance: 1500), now: t0), .accepted)
        XCTAssertEqual(follower.receive(activityState(at: 15, distance: 1000), now: t0), .ignored)
        XCTAssertEqual(follower.receive(activityState(at: 30, distance: 900), now: t0), .ignored)
        XCTAssertEqual(follower.state?.activity?.distanceMeters, 1500)
        XCTAssertEqual(follower.receive(activityState(at: 45, distance: 1600, status: "ended"), now: t0),
                       .ended(.finish(sessionId: sessionId)))
        XCTAssertEqual(follower.receive(activityState(at: 60, distance: 1700), now: t0), .ignored)
    }

    // MARK: Reading a state

    func testReadsASetsRestAndTimedExercises() throws {
        let state = try XCTUnwrap(PhoneWorkoutState(message: phoneState(restDeadline: 60)))
        XCTAssertEqual(state.sessionId, sessionId)
        XCTAssertEqual(state.name, "Synthetic push day")
        XCTAssertEqual(state.currentSetId, set1)
        XCTAssertEqual(state.exercises.map(\.name), ["Synthetic press", "Synthetic hold"])
        XCTAssertEqual(state.exercises[1].kind, "duration")
        let first = state.exercises[0].sets[0]
        XCTAssertEqual(first.reps, 8)
        XCTAssertEqual(first.loadGrams, 60000)
        XCTAssertEqual(first.restSeconds, 75)
        XCTAssertEqual(state.exercises[0].sets[1].inputUnit, "lb")
        XCTAssertEqual(state.restDeadline, t0.addingTimeInterval(60))
        XCTAssertEqual(state.restRemaining(now: t0.addingTimeInterval(20)) ?? 0, 40, accuracy: 0.01)
        XCTAssertNil(state.restRemaining(now: t0.addingTimeInterval(61)))
    }

    func testAWatchOwnedStateIsNotAPhoneWorkout() {
        XCTAssertNil(PhoneWorkoutState(message: phoneState(owner: "watch")))
        XCTAssertNil(PhoneWorkoutState(message: TestMessages.binding()))
    }

    func testElapsedSubtractsPausesAndNoRestWhilePaused() throws {
        let running = try XCTUnwrap(PhoneWorkoutState(message: phoneState(pausedSeconds: 40)))
        XCTAssertEqual(running.elapsed(now: t0.addingTimeInterval(300)), 260, accuracy: 0.01)
        let paused = try XCTUnwrap(
            PhoneWorkoutState(
                message: phoneState(status: "paused", restDeadline: 600, pausedAt: 100, pausedSeconds: 10)))
        XCTAssertEqual(paused.elapsed(now: t0.addingTimeInterval(300)), 90, accuracy: 0.01)
        XCTAssertNil(paused.restRemaining(now: t0.addingTimeInterval(300)))
    }

    // MARK: Account and the join rule

    func testAStateForTheBoundKeyIsAcceptedAndAnotherKeyIsNot() {
        let follower = session()
        XCTAssertEqual(follower.receive(phoneState(key: keyB), now: t0), .wrongAccount)
        XCTAssertNil(follower.state)
        XCTAssertEqual(follower.receive(phoneState(), now: t0), .accepted)
        XCTAssertEqual(follower.state?.sessionId, sessionId)
    }

    func testShouldJoinRule() throws {
        let state = try XCTUnwrap(PhoneWorkoutState(message: phoneState()))
        XCTAssertTrue(FollowerSession.shouldJoin(boundAccountKey: keyA, state: state, hasOwnSession: false))
        // An own active or paused session never joins.
        XCTAssertFalse(FollowerSession.shouldJoin(boundAccountKey: keyA, state: state, hasOwnSession: true))
        // Another account, or no binding at all.
        XCTAssertFalse(FollowerSession.shouldJoin(boundAccountKey: keyB, state: state, hasOwnSession: false))
        XCTAssertFalse(FollowerSession.shouldJoin(boundAccountKey: nil, state: state, hasOwnSession: false))
        // A workout that already ended is not joined.
        let ended = try XCTUnwrap(
            PhoneWorkoutState(message: phoneState(status: "ended", endReason: "completed")))
        XCTAssertFalse(FollowerSession.shouldJoin(boundAccountKey: keyA, state: ended, hasOwnSession: false))
    }

    func testOlderAndDuplicateStatesAreIgnoredAndAnotherSessionIsIgnored() {
        let follower = session()
        XCTAssertEqual(follower.receive(phoneState(at: 10, id: "99999999-3333-4333-8333-000000000010"), now: t0), .accepted)
        XCTAssertEqual(follower.receive(phoneState(at: 5), now: t0), .ignored)
        XCTAssertEqual(
            follower.receive(phoneState(at: 10, id: "99999999-3333-4333-8333-000000000010"), now: t0), .ignored)
        XCTAssertEqual(
            follower.receive(phoneState(at: 20, sessionId: "cccccccc-cccc-4ccc-8ccc-cccccccccccc"), now: t0),
            .ignored)
        XCTAssertEqual(follower.state?.sessionId, sessionId)
        XCTAssertEqual(follower.receive(phoneState(at: 30, set1Status: "completed"), now: t0), .accepted)
        XCTAssertEqual(follower.state?.currentSetId, set2)
    }

    // MARK: Commands

    func testACommandIsConfirmedByAppliedIdsAndRejectedWithItsReason() throws {
        let follower = session()
        follower.receive(phoneState(), now: t0)
        let log = try XCTUnwrap(follower.logSet(setId: set1, reps: 8, loadGrams: 60000, now: t0))
        let skip = try XCTUnwrap(follower.skipSet(setId: set2, now: t0))
        XCTAssertEqual(log.phase, .pending)
        XCTAssertTrue(follower.isSaving(setId: set1))
        follower.receive(
            phoneState(at: 1, applied: [log.id], rejected: [["command_id": skip.id, "reason": "not_allowed"]]),
            now: t0.addingTimeInterval(1))
        XCTAssertFalse(follower.isSaving(setId: set1))
        XCTAssertNil(follower.commands.first { $0.id == log.id }, "an applied command is gone")
        let refused = try XCTUnwrap(follower.commands.first { $0.id == skip.id })
        XCTAssertEqual(refused.phase, .rejected("not_allowed"))
    }

    func testCommandsAreValidContractMessagesForTheBoundAccount() throws {
        let follower = session()
        follower.receive(phoneState(), now: t0)
        let sent: [FollowerCommand?] = [
            follower.logSet(setId: set1, reps: 8, loadGrams: 60000, rpe: 8, now: t0),
            follower.skipSet(setId: set2, now: t0),
            follower.addSet(exerciseId: "ex-press", now: t0),
            follower.startRest(seconds: 90, now: t0),
            follower.clearRest(now: t0),
            follower.pause(now: t0),
            follower.resume(now: t0),
            follower.finish(now: t0),
            follower.discard(now: t0),
        ]
        var names: [String] = []
        for command in sent {
            let c = try XCTUnwrap(command)
            let message = try WatchMessage(json: Data(c.json.utf8))
            XCTAssertEqual(message.accountKey, keyA)
            guard case .sessionCommand(let body) = message.body else { return XCTFail("not a command") }
            XCTAssertEqual(body.sessionId, sessionId)
            XCTAssertEqual(body.commandId, c.id)
            names.append(body.command)
        }
        XCTAssertEqual(
            names, ["log_set", "skip_set", "add_set", "start_rest", "clear_rest", "pause", "resume", "finish", "discard"])
    }

    func testALoggedSetBecomesACorrectionAndKeepsItsPosition() throws {
        let follower = session()
        follower.receive(phoneState(set1Status: "completed"), now: t0)
        let c = try XCTUnwrap(follower.logSet(setId: set1, reps: 10, loadGrams: 62500, now: t0))
        let message = try WatchMessage(json: Data(c.json.utf8))
        guard case .sessionCommand(let body) = message.body else { return XCTFail("not a command") }
        XCTAssertEqual(body.command, "correct_set")
        XCTAssertEqual(body.set?.exerciseId, "ex-press")
        XCTAssertEqual(body.set?.position, 0)
        XCTAssertEqual(body.set?.reps, 10)
        XCTAssertEqual(body.set?.loadGrams, 62500)
    }

    func testAnUnknownSetSendsNothing() {
        let follower = session()
        follower.receive(phoneState(), now: t0)
        XCTAssertNil(follower.logSet(setId: "dddddddd-dddd-4ddd-8ddd-ddddddddddff", reps: 1, now: t0))
        XCTAssertNil(follower.skipSet(setId: "dddddddd-dddd-4ddd-8ddd-ddddddddddff", now: t0))
        XCTAssertNil(follower.addSet(exerciseId: "no-such", now: t0))
        XCTAssertTrue(follower.commands.isEmpty)
    }

    func testNothingIsSentWithoutAStateOrWhileStale() {
        let follower = session()
        XCTAssertNil(follower.pause(now: t0))
        follower.receive(phoneState(), now: t0)
        XCTAssertFalse(follower.isStale(now: t0.addingTimeInterval(89)))
        XCTAssertTrue(follower.isStale(now: t0.addingTimeInterval(90)))
        XCTAssertNil(follower.pause(now: t0.addingTimeInterval(91)))
        follower.receive(phoneState(at: 100), now: t0.addingTimeInterval(100))
        XCTAssertFalse(follower.isStale(now: t0.addingTimeInterval(100)))
        XCTAssertNotNil(follower.pause(now: t0.addingTimeInterval(101)))
    }

    func testAPendingCommandIsResentEvery5SecondsFor30SecondsThenFails() throws {
        let follower = session()
        follower.receive(phoneState(), now: t0)
        let c = try XCTUnwrap(follower.pause(now: t0))
        XCTAssertTrue(follower.dueResends(now: t0.addingTimeInterval(4)).isEmpty)
        XCTAssertEqual(follower.dueResends(now: t0.addingTimeInterval(5)), [c.json])
        XCTAssertTrue(follower.dueResends(now: t0.addingTimeInterval(9)).isEmpty)
        XCTAssertEqual(follower.dueResends(now: t0.addingTimeInterval(10)), [c.json])
        var last = t0.addingTimeInterval(10)
        while last < t0.addingTimeInterval(29) {
            last = last.addingTimeInterval(1)
            _ = follower.dueResends(now: last)
        }
        XCTAssertTrue(follower.dueResends(now: t0.addingTimeInterval(30)).isEmpty)
        XCTAssertEqual(follower.commands.first?.phase, .failed)
        // Retrying keeps the command id and starts again.
        let again = try XCTUnwrap(follower.retry(commandId: c.id, now: t0.addingTimeInterval(40)))
        XCTAssertEqual(again, c.json)
        XCTAssertEqual(follower.commands.first?.phase, .pending)
    }

    func testNoResendWhileStale() throws {
        let follower = session()
        follower.receive(phoneState(), now: t0)
        _ = try XCTUnwrap(follower.pause(now: t0.addingTimeInterval(80)))
        XCTAssertTrue(follower.dueResends(now: t0.addingTimeInterval(95)).isEmpty)
    }

    func testCommandsAreDroppedWhenTheSessionEnds() throws {
        let follower = session()
        follower.receive(phoneState(), now: t0)
        _ = try XCTUnwrap(follower.pause(now: t0))
        follower.receive(phoneState(at: 5, status: "ended", endReason: "completed"), now: t0)
        XCTAssertTrue(follower.commands.isEmpty)
    }

    // MARK: How it ends

    func testCompletedEndsWithFinishAndLink() {
        let follower = session()
        follower.receive(phoneState(), now: t0)
        XCTAssertEqual(
            follower.receive(phoneState(at: 5, status: "ended", endReason: "completed"), now: t0),
            .ended(.finish(sessionId: sessionId)))
        XCTAssertNil(follower.state)
        // A late state of the ended session is not a new workout.
        XCTAssertEqual(follower.receive(phoneState(at: 9), now: t0), .ignored)
    }

    func testDiscardedEndsWithDiscard() {
        let follower = session()
        follower.receive(phoneState(), now: t0)
        XCTAssertEqual(
            follower.receive(phoneState(at: 5, status: "ended", endReason: "discarded"), now: t0),
            .ended(.discard(sessionId: sessionId)))
    }

    func testAnEndedStateOfAnotherAccountOrSessionChangesNothing() {
        let follower = session()
        follower.receive(phoneState(), now: t0)
        XCTAssertEqual(
            follower.receive(phoneState(key: keyB, at: 5, status: "ended", endReason: "completed"), now: t0),
            .wrongAccount)
        XCTAssertEqual(
            follower.receive(
                phoneState(at: 6, status: "ended", endReason: "completed", sessionId: "cccccccc-cccc-4ccc-8ccc-cccccccccccc"),
                now: t0), .ignored)
        XCTAssertNotNil(follower.state)
    }

    func testSixHoursWithoutAStateGivesDiscard() {
        let follower = session()
        follower.receive(phoneState(), now: t0)
        XCTAssertNil(follower.silenceEnd(now: t0.addingTimeInterval(6 * 3600 - 1)))
        XCTAssertEqual(
            follower.silenceEnd(now: t0.addingTimeInterval(6 * 3600)), .discard(sessionId: sessionId))
        // Nothing to end without a state.
        XCTAssertNil(session().silenceEnd(now: t0.addingTimeInterval(7 * 3600)))
    }

    // MARK: Recovery after a relaunch

    func testARecoveredFollowerHasNoStateUntilTheNextOne() {
        let follower = FollowerSession(accountKey: keyA, makeId: ids(), recovering: sessionId, now: t0)
        XCTAssertNil(follower.state)
        XCTAssertEqual(follower.sessionId, sessionId)
        // A state of another session than the recovered one is not taken.
        XCTAssertEqual(
            follower.receive(phoneState(sessionId: "cccccccc-cccc-4ccc-8ccc-cccccccccccc"), now: t0), .ignored)
        XCTAssertEqual(follower.receive(phoneState(), now: t0), .accepted)
        // The 6 h rule counts from the recovery when no state arrives.
        let silent = FollowerSession(accountKey: keyA, makeId: ids(), recovering: sessionId, now: t0)
        XCTAssertEqual(
            silent.silenceEnd(now: t0.addingTimeInterval(6 * 3600)), .discard(sessionId: sessionId))
    }

    func testNoHealthValueIsInACommand() throws {
        let follower = session()
        follower.receive(phoneState(), now: t0)
        let c = try XCTUnwrap(follower.logSet(setId: set1, reps: 8, loadGrams: 60000, now: t0))
        let text = c.json.lowercased()
        for word in ["heart", "kcal", "energy", "bpm"] { XCTAssertFalse(text.contains(word), word) }
    }

    func testPauseTransitionsAreReportedOncePerChange() {
        let follower = session()
        // An active first state is no change.
        XCTAssertEqual(follower.receive(phoneState(at: 1), now: t0), .accepted)
        XCTAssertNil(follower.pauseTransition)
        // Paused: the HealthKit session must pause.
        XCTAssertEqual(
            follower.receive(phoneState(at: 2, status: "paused", pausedAt: 2), now: t0.addingTimeInterval(2)),
            .accepted)
        XCTAssertEqual(follower.pauseTransition, .pause)
        // Paused again (the 30 s beat): nothing new.
        XCTAssertEqual(
            follower.receive(phoneState(at: 3, status: "paused", pausedAt: 2), now: t0.addingTimeInterval(3)),
            .accepted)
        XCTAssertNil(follower.pauseTransition)
        // Active again: resume.
        XCTAssertEqual(follower.receive(phoneState(at: 4, pausedSeconds: 2), now: t0.addingTimeInterval(4)), .accepted)
        XCTAssertEqual(follower.pauseTransition, .resume)
    }

    func testAFirstPausedStatePausesTheSession() {
        let follower = session()
        XCTAssertEqual(
            follower.receive(phoneState(at: 1, status: "paused", pausedAt: 1), now: t0.addingTimeInterval(1)),
            .accepted)
        XCTAssertEqual(follower.pauseTransition, .pause)
    }

    func testAnIgnoredStateKeepsNoStalePauseTransition() {
        let follower = session()
        _ = follower.receive(phoneState(at: 2, status: "paused", pausedAt: 2), now: t0)
        XCTAssertEqual(follower.pauseTransition, .pause)
        // An older state is ignored; the transition was already taken.
        XCTAssertEqual(follower.receive(phoneState(at: 1), now: t0), .ignored)
        XCTAssertNil(follower.pauseTransition)
    }

    // MARK: What the set page shows is what Log set sends

    func testAnEmptyPlannedSetIsPrefilledFromTheLastCompletedSetOfItsExercise() throws {
        let follower = session()
        _ = follower.receive(phoneState(at: 1, set1Status: "completed"), now: t0)
        let state = try XCTUnwrap(follower.state)
        let values = try XCTUnwrap(state.prefill(setId: set2, unit: "kg"))
        XCTAssertEqual(values.reps, 8)
        // The set keeps the unit the phone entered it in; 60 kg is 132.3 lb,
        // shown as 130 lb on the 5 lb crown step, so 130 lb is sent.
        XCTAssertEqual(values.inputUnit, "lb")
        XCTAssertEqual(SetInput.value(of: .weight, in: values), 130)
        XCTAssertEqual(values.loadGrams, SetInput.grams(displayWeight: 130, unit: "lb"))
        XCTAssertNil(values.durationSeconds)
    }

    func testAnEmptyPlannedSetWithNothingBeforeItGetsTheDefaultReps() throws {
        let follower = session()
        _ = follower.receive(phoneState(at: 1), now: t0)
        let state = try XCTUnwrap(follower.state)
        let values = try XCTUnwrap(state.prefill(setId: set2, unit: "kg"))
        // The set page shows 10 reps, so 10 reps is what goes to the phone.
        XCTAssertEqual(values.reps, 10)
        XCTAssertEqual(SetInput.value(of: .reps, in: values), 10)
        XCTAssertNil(values.loadGrams)
    }

    func testAPlannedSetKeepsItsOwnTargets() throws {
        let follower = session()
        _ = follower.receive(phoneState(at: 1), now: t0)
        let state = try XCTUnwrap(follower.state)
        let values = try XCTUnwrap(state.prefill(setId: set1, unit: "lb"))
        XCTAssertEqual(values.reps, 8)
        XCTAssertEqual(values.loadGrams, 60000)
        XCTAssertEqual(values.inputUnit, "kg")
    }

    func testATimedSetIsPrefilledWithSeconds() throws {
        let follower = session()
        _ = follower.receive(phoneState(at: 1), now: t0)
        let state = try XCTUnwrap(follower.state)
        let values = try XCTUnwrap(state.prefill(setId: "dddddddd-dddd-4ddd-8ddd-dddddddddd03", unit: "kg"))
        XCTAssertEqual(values.durationSeconds, 30)
        XCTAssertNil(values.reps)
    }

    func testAnUnknownSetHasNoPrefill() throws {
        let follower = session()
        _ = follower.receive(phoneState(at: 1), now: t0)
        XCTAssertNil(try XCTUnwrap(follower.state).prefill(setId: "dddddddd-dddd-4ddd-8ddd-dddddddddd99", unit: "kg"))
    }

    func testLoggingThePrefilledValuesSendsReps() throws {
        let follower = session()
        _ = follower.receive(phoneState(at: 1, set1Status: "completed"), now: t0)
        let values = try XCTUnwrap(follower.state?.prefill(setId: set2, unit: "kg"))
        let command = try XCTUnwrap(
            follower.logSet(
                setId: values.setId, reps: values.reps, durationSeconds: values.durationSeconds,
                loadGrams: values.loadGrams, inputUnit: values.inputUnit, now: t0))
        let message = try WatchMessage(json: Data(command.json.utf8))
        guard case .sessionCommand(let sent) = message.body else { return XCTFail("not a command") }
        XCTAssertEqual(sent.set?.reps, 8)
        XCTAssertEqual(sent.set?.loadGrams, values.loadGrams)
    }

    func testTheShownWeightIsTheSentWeightOffTheCrownStep() throws {
        // A 12 kg set on the phone: the 2.5 kg crown shows 12.5, so 12.5 is sent.
        let follower = session()
        let raw = try phoneState(at: 1, set1Status: "completed").jsonData()
        let text = String(decoding: raw, as: UTF8.self).replacingOccurrences(of: "60000", with: "12000")
        XCTAssertEqual(follower.receive(try WatchMessage(json: Data(text.utf8)), now: t0), .accepted)
        let values = try XCTUnwrap(follower.state?.prefill(setId: set2, unit: "kg"))
        let shown = SetInput.value(of: .weight, in: values)
        XCTAssertEqual(values.loadGrams, SetInput.grams(displayWeight: shown, unit: values.inputUnit))
    }

    func testAWorkingSetDoesNotTakeAWarmUpsValues() throws {
        let follower = session()
        let warm = "dddddddd-dddd-4ddd-8ddd-dddddddddd04"
        let work = "dddddddd-dddd-4ddd-8ddd-dddddddddd05"
        let body: [String: Any] = [
            "session_id": sessionId, "owner": "phone", "status": "active", "name": "Synthetic",
            "started_at_utc": iso(t0), "last_sequence": 3, "current_set_id": work,
            "exercises": [[
                "exercise_id": "ex-press", "name": "Synthetic press", "kind": "reps",
                "sets": [
                    ["set_id": warm, "position": 0, "kind": "warmup", "status": "completed", "input_unit": "kg",
                     "reps": 12, "load_grams": 20000] as [String: Any],
                    ["set_id": work, "position": 1, "kind": "working", "status": "planned", "input_unit": "kg"],
                ],
            ] as [String: Any]],
        ]
        _ = follower.receive(
            WatchMessage(
                messageId: "99999999-3333-4333-8333-000000000001", sentAtUtc: iso(t0), accountKey: keyA,
                body: .sessionState(sessionId: sessionId, raw: body)), now: t0)
        let values = try XCTUnwrap(follower.state?.prefill(setId: work, unit: "kg"))
        XCTAssertEqual(values.reps, 10)
        XCTAssertNil(values.loadGrams)
    }

    // MARK: One notice for the commands that did not go through

    func testOneNoticeAtATimeAndAFailureComesBeforeARefusal() throws {
        let follower = session()
        _ = follower.receive(phoneState(at: 1), now: t0)
        let failed = try XCTUnwrap(follower.logSet(setId: set1, reps: 8, now: t0))
        _ = follower.receive(phoneState(at: 20), now: t0.addingTimeInterval(20))
        _ = follower.dueResends(now: t0.addingTimeInterval(31))
        let refused = try XCTUnwrap(follower.skipSet(setId: set2, now: t0.addingTimeInterval(32)))
        _ = follower.receive(
            phoneState(at: 33, rejected: [["command_id": refused.id, "reason": "not_allowed"]]),
            now: t0.addingTimeInterval(33))
        // The newer refusal does not hide the failure that can be tried again.
        XCTAssertEqual(follower.problem?.id, failed.id)
        XCTAssertEqual(follower.problem?.phase, .failed)
        follower.dismiss(commandId: failed.id)
        XCTAssertEqual(follower.problem?.id, refused.id)
        follower.dismiss(commandId: refused.id)
        XCTAssertNil(follower.problem)
    }

    func testAPendingCommandIsNotAProblemAndARefusalIs() throws {
        let follower = session()
        _ = follower.receive(phoneState(at: 1), now: t0)
        let command = try XCTUnwrap(follower.logSet(setId: set1, reps: 8, now: t0))
        XCTAssertNil(follower.problem)
        _ = follower.receive(
            phoneState(at: 2, rejected: [["command_id": command.id, "reason": "invalid_values"]]),
            now: t0.addingTimeInterval(2))
        XCTAssertEqual(follower.problem?.phase, .rejected("invalid_values"))
    }
}
