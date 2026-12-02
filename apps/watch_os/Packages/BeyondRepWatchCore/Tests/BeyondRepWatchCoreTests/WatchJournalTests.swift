import XCTest
@testable import BeyondRepWatchCore

final class WatchJournalTests: XCTestCase {
    private let key = String(repeating: "0123456789abcdef", count: 4)
    private let session = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private var url: URL { dir.appendingPathComponent("journal.sqlite") }

    private func machine() -> SessionMachine {
        var tick = 0
        let base = Date(timeIntervalSince1970: 1_792_000_000)
        return SessionMachine(
            sessionId: session, owner: "watch", accountKey: key, deviceId: "watch-installation-a",
            clock: { tick += 1; return base.addingTimeInterval(TimeInterval(tick)) }, timeZone: "Asia/Kolkata")
    }

    private func set(_ n: Int) -> SetValues {
        SetValues(
            setId: "dddddddd-dddd-4ddd-8ddd-00000000000\(n)", exerciseId: "builtin.v1.synthetic-move-1",
            position: n, reps: 8, loadGrams: 60000)
    }

    /// Records a started session with `sets` logged sets; returns the events.
    @discardableResult
    private func recordSession(_ journal: WatchJournal, sets: Int) throws -> [WorkoutEventV2] {
        var m = machine()
        var events = try m.start(name: "Synthetic push day")
        try journal.record(events, sessionState: replay(events))
        if sets > 0 {
            for n in 1...sets {
                let event = try m.log(set: set(n))
                events.append(event)
                try journal.record(event, sessionState: replay(events))
            }
        }
        return events
    }

    private func fixture(_ name: String) throws -> WatchMessage {
        try WatchMessage(json: FixtureLoader.json("contracts/watch_link/v1/fixtures/valid/\(name).json"))
    }

    func testStandaloneActivitySurvivesRestartAndCompletionAck() throws {
        let journal = try WatchJournal(url: url)
        try journal.saveBinding(TestMessages.binding(key))
        var activity = try ActivitySession(
            id: session, accountKey: key, kind: .run, indoor: true,
            startedAtMs: 1000000, offsetMinutes: 330,
            completionMessageId: "77777777-3333-4333-8333-000000000721")
        try journal.startActivity(activity)
        let prior = activity.revision
        try activity.checkpoint(atMs: 1060000, distanceMeters: 250, source: .platformMeasured)
        try journal.updateActivity(activity, expectedRevision: prior)
        let beforePause = activity.revision
        try activity.pause(atMs: 1060000)
        try journal.updateActivity(activity, expectedRevision: beforePause)
        let reopened = try WatchJournal(url: url)
        var restored = try XCTUnwrap(reopened.activeActivity(accountKey: key))
        XCTAssertEqual(restored, activity)
        XCTAssertEqual(restored.movingSeconds(atMs: 1180000), 60)
        let beforeResume = restored.revision
        try restored.resume(atMs: 1180000)
        try reopened.updateActivity(restored, expectedRevision: beforeResume)
        let beforeFinish = restored.revision
        try restored.finish(atMs: 1240000)
        try reopened.updateActivity(restored, expectedRevision: beforeFinish)
        XCTAssertEqual(restored.movingSeconds(atMs: 1300000), 120)
        XCTAssertEqual(try reopened.pendingActivityFinishes(accountKey: key), [restored])
        let message = try reopened.completeActivity(restored, healthkitWorkoutUuid: nil)
        XCTAssertEqual(try reopened.completeActivity(restored, healthkitWorkoutUuid: nil).messageId, message.messageId)
        XCTAssertEqual(try reopened.pendingCompleted(limit: 20).count, 1)
        XCTAssertNil(try reopened.activeActivity(accountKey: key))
        XCTAssertEqual(try reopened.applyAck(ackedMessageId: message.messageId, result: "stored"),
                       .delivered(sessionId: session))
        XCTAssertEqual(try reopened.pendingCompleted(limit: 20).count, 0)
        XCTAssertEqual(try reopened.completedActivities(accountKey: key).count, 1)
        XCTAssertEqual(try reopened.completedActivities(accountKey: key).first?.distanceMeters, 250)
        try reopened.clearAccount(key, wipeUnsent: true)
        XCTAssertTrue(try reopened.completedActivities(accountKey: key).isEmpty)
    }

    func testActivityRejectsStaleRevisionAndWrongAccount() throws {
        let journal = try WatchJournal(url: url)
        try journal.saveBinding(TestMessages.binding(key))
        var activity = try ActivitySession(
            id: session, accountKey: key, kind: .walk, indoor: false,
            startedAtMs: 1000000, offsetMinutes: 0,
            completionMessageId: "77777777-3333-4333-8333-000000000722")
        try journal.startActivity(activity)
        XCTAssertNil(activity.distanceMeters)
        let before = activity.revision
        try activity.pause(atMs: 1030000)
        try journal.updateActivity(activity, expectedRevision: before)
        XCTAssertThrowsError(try journal.updateActivity(activity, expectedRevision: before))
        XCTAssertThrowsError(try activity.resume(atMs: 1020000))
        try journal.clearAccount(key, wipeUnsent: false)
        try journal.saveBinding(TestMessages.binding(TestMessages.keyB))
        XCTAssertNil(try journal.activeActivity(accountKey: TestMessages.keyB))
        XCTAssertThrowsError(try journal.updateActivity(activity, expectedRevision: activity.revision))
    }

    func testActivityRemoteCommandsAreAtomicAndReplaySafe() throws {
        let journal = try WatchJournal(url: url)
        try journal.saveBinding(TestMessages.binding(key))
        let state = try ActivitySession(
            id: session, accountKey: key, kind: .run, indoor: false,
            startedAtMs: 1000000, offsetMinutes: 0,
            completionMessageId: "77777777-3333-4333-8333-000000000731")
        try journal.startActivity(state)
        let pause = SessionCommand(sessionId: session,
            commandId: "77777777-3333-4333-8333-000000000732", command: "pause")
        let paused = try journal.applyActivityCommand(pause, accountKey: key, atMs: 1030000)
        XCTAssertEqual(paused.phase, .paused)
        let reopened = try WatchJournal(url: url)
        XCTAssertEqual(try reopened.applyActivityCommand(pause, accountKey: key, atMs: 1120000), paused)
        XCTAssertEqual(try reopened.commandResult(sessionId: session, commandId: pause.commandId)?.result, "applied")
        let forbidden = SessionCommand(sessionId: session,
            commandId: "77777777-3333-4333-8333-000000000733", command: "clear_rest")
        XCTAssertEqual(try reopened.applyActivityCommand(forbidden, accountKey: key, atMs: 1120000), paused)
        XCTAssertEqual(try reopened.commandResult(sessionId: session, commandId: forbidden.commandId)?.reason, "not_allowed")
        XCTAssertThrowsError(try reopened.applyActivityCommand(pause, accountKey: TestMessages.keyB, atMs: 1120000))
        let finish = SessionCommand(sessionId: session,
            commandId: "77777777-3333-4333-8333-000000000734", command: "finish")
        let finishing = try reopened.applyActivityCommand(finish, accountKey: key, atMs: 1120000)
        XCTAssertEqual(finishing.phase, .finishing)
        XCTAssertEqual(finishing.movingSeconds(atMs: 1200000), 30)
        XCTAssertEqual(try reopened.applyActivityCommand(finish, accountKey: key, atMs: 1200000), finishing)
        XCTAssertEqual(try reopened.pendingActivityFinishes(accountKey: key), [finishing])
    }

    func testActivityLiveMessageUsesOwnerMetricsAndPausedClock() throws {
        var state = try ActivitySession(
            id: session, accountKey: key, kind: .run, indoor: false,
            startedAtMs: 1000000, offsetMinutes: 0,
            completionMessageId: "77777777-3333-4333-8333-000000000735")
        try state.checkpoint(atMs: 1300000, distanceMeters: 1000, source: .platformMeasured)
        try state.pause(atMs: 1300000)
        let message = try state.liveMessage(atMs: 1420000,
            messageId: "77777777-3333-4333-8333-000000000736")
        guard case .sessionState(let id, let raw) = message.body else {
            return XCTFail("Expected session state")
        }
        XCTAssertEqual(id, session)
        XCTAssertEqual(raw["owner"] as? String, "watch")
        XCTAssertEqual(raw["status"] as? String, "paused")
        XCTAssertNotNil(raw["paused_at_utc"])
        XCTAssertEqual((raw["activity"] as? [String: Any])?["moving_seconds"] as? Int, 300)
        XCTAssertEqual((raw["activity"] as? [String: Any])?["distance_meters"] as? Int, 1000)
        XCTAssertEqual((raw["exercises"] as? [Any])?.count, 0)
        XCTAssertNil(raw["rest_deadline_utc"])
    }

    func testRoutePacketValidatesSegmentsAndDigest() throws {
        // Cross-platform golden: 2 segments, 3 synthetic points, big endian.
        let fixture = try FixtureLoader.json("contracts/activity_route/v1/fixtures/route_packet.json")
        let golden = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture) as? [String: Any])
        let bytes = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(golden["base64"] as? String)))
        let digest = try XCTUnwrap(golden["sha256"] as? String)
        let route = try ActivityRoutePacket.decode(bytes, sha256: digest, maxElapsedDeciseconds: 600)
        XCTAssertEqual(route.map { $0.count }, [2, 1])
        XCTAssertEqual(route[0][0], ActivityRoutePacket.Point(latitudeE7: 100, longitudeE7: -100,
                                                            elapsedDeciseconds: 0, accuracyDm: 50))
        XCTAssertEqual(route[1][0].elapsedDeciseconds, 500)
        XCTAssertEqual(try ActivityRoutePacket.encode(route), bytes)
        XCTAssertThrowsError(try ActivityRoutePacket.decode(bytes, sha256: digest, maxElapsedDeciseconds: 499))
        XCTAssertThrowsError(try ActivityRoutePacket.decode(bytes + Data([0]), sha256: digest, maxElapsedDeciseconds: 600))
        XCTAssertThrowsError(try ActivityRoutePacket.decode(bytes, sha256: String(repeating: "0", count: 64), maxElapsedDeciseconds: 600))
        XCTAssertThrowsError(try ActivityRoutePacket.encode([[
            .init(latitudeE7: 900_000_001, longitudeE7: 0, elapsedDeciseconds: 0, accuracyDm: 50)
        ]]))
        XCTAssertThrowsError(try ActivityRoutePacket.encode([[
            .init(latitudeE7: 0, longitudeE7: 0, elapsedDeciseconds: 2, accuracyDm: 50),
            .init(latitudeE7: 0, longitudeE7: 0, elapsedDeciseconds: 1, accuracyDm: 50),
        ]]))
    }

    func testRouteArchivePersistsAndQuarantinesUnsentRoutes() throws {
        let journal = try WatchJournal(url: url)
        try journal.saveBinding(TestMessages.binding(key))
        let archiveURL = dir.appendingPathComponent("routes.sqlite")
        let archive = try WatchRouteArchive(url: archiveURL, boundAccount: { try journal.binding()?.accountKey })
        let other = "bbbbbbbb-bbbb-4bbb-8bbb-000000000001"
        let p = ActivityRoutePacket.Point(latitudeE7: 100, longitudeE7: -100, elapsedDeciseconds: 0, accuracyDm: 50)
        let q = ActivityRoutePacket.Point(latitudeE7: 200, longitudeE7: -200, elapsedDeciseconds: 50, accuracyDm: 50)
        for id in [session,other] {
            try archive.begin(accountKey:key,workoutId:id,kind:"run",startedAtMs:1000000)
            try archive.append(accountKey:key,workoutId:id,points:[p],startsSegment:true)
            try archive.append(accountKey:key,workoutId:id,points:[q],startsSegment:true)
            try archive.finish(accountKey:key,workoutId:id,completedAtMs:1010000)
        }
        let reopened = try WatchRouteArchive(url:archiveURL,boundAccount:{try journal.binding()?.accountKey})
        XCTAssertEqual(try reopened.segments(accountKey:key,workoutId:session), [[p],[q]])
        let digest = ActivityRoutePacket.digest(try ActivityRoutePacket.encode([[p],[q]]))
        XCTAssertThrowsError(try reopened.markDelivered(accountKey:key,workoutId:session,sha256:String(repeating:"0",count:64)))
        try reopened.markDelivered(accountKey:key,workoutId:session,sha256:digest)
        try journal.clearAccount(key,wipeUnsent:false)
        XCTAssertThrowsError(try reopened.entries(accountKey:key))
        let job = try XCTUnwrap(journal.routeAccountCleanups().first)
        XCTAssertFalse(job.wipe)
        try reopened.clearAccount(job.accountKey,wipe:job.wipe)
        try journal.finishRouteAccountCleanup(accountKey:job.accountKey,wipe:job.wipe)
        try journal.saveBinding(TestMessages.binding(TestMessages.keyB))
        XCTAssertTrue(try reopened.entries(accountKey:TestMessages.keyB).isEmpty)
        XCTAssertThrowsError(try reopened.entries(accountKey:key))
        try journal.saveBinding(TestMessages.binding(key))
        XCTAssertEqual(try reopened.entries(accountKey:key).map(\.id), [other])
        try reopened.delete(accountKey:key,workoutId:other)
        XCTAssertThrowsError(try reopened.begin(accountKey:key,workoutId:other,kind:"run",startedAtMs:1000000))
        try journal.clearAccount(key,wipeUnsent:true)
        let wipe = try XCTUnwrap(journal.routeAccountCleanups().first)
        XCTAssertTrue(wipe.wipe)
        try reopened.clearAccount(wipe.accountKey,wipe:wipe.wipe)
        try journal.finishRouteAccountCleanup(accountKey:wipe.accountKey,wipe:wipe.wipe)
        XCTAssertTrue(try journal.routeAccountCleanups().isEmpty)
    }

    func testRouteReplicaRequiresMatchingIdentityAndCannotResurrect() throws {
        let journal = try WatchJournal(url:url)
        try journal.saveBinding(TestMessages.binding(key))
        let archive = try WatchRouteArchive(url:dir.appendingPathComponent("replica.sqlite"),
            boundAccount:{try journal.binding()?.accountKey})
        let packet = try ActivityRoutePacket.encode([[.init(latitudeE7:100,longitudeE7:-100,elapsedDeciseconds:0,accuracyDm:50)]])
        let hash = ActivityRoutePacket.digest(packet)
        let raw: [String:Any] = ["v":1,"type":"file","account_key":key,
            "epoch":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","transfer_id":"cccccccc-cccc-4ccc-8ccc-cccccccccccc",
            "workout_id":session,"origin":"northstar_phone","kind":"run","start_ms":1000000,"end_ms":1001000,
            "sha256":hash,"size":packet.count]
        let wire = try RouteWire(json:String(decoding:JSONSerialization.data(withJSONObject:raw),as:UTF8.self))
        try archive.importReplica(wire,packet:packet)
        try archive.importReplica(wire,packet:packet)
        XCTAssertEqual(try archive.entries(accountKey:key).first?.delivered,true)
        XCTAssertThrowsError(try archive.importReplica(wire,packet:packet+Data([0])))
        var invalid = raw
        invalid["coordinates"] = [0,0]
        XCTAssertThrowsError(try RouteWire(json:String(decoding:JSONSerialization.data(withJSONObject:invalid),as:UTF8.self)))
        try archive.delete(accountKey:key,workoutId:session)
        XCTAssertThrowsError(try archive.importReplica(wire,packet:packet))
    }

    func testBackgroundRouteGrantSurvivesRestartAndRejectsOldGeneration() throws {
        let journal = try WatchJournal(url:url)
        try journal.saveBinding(TestMessages.binding(key))
        let path = dir.appendingPathComponent("background-routes.sqlite")
        let archive = try WatchRouteArchive(url:path,boundAccount:{try journal.binding()?.accountKey})
        let epoch = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
        let next = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
        func grant(_ generation: String, _ enabled: Bool, _ time: Int64) throws -> RouteWire {
            let raw: [String:Any] = ["v":1,"type":"hello","account_key":key,
                "epoch":generation,"transfer_id":session,"workout_id":"00000000-0000-4000-8000-000000000000",
                "enabled":enabled,"sent_at_ms":time]
            return try RouteWire(json:String(decoding:JSONSerialization.data(withJSONObject:raw),as:UTF8.self))
        }
        XCTAssertTrue(try archive.saveBackgroundGrant(grant(epoch,true,1000)))
        let reopened = try WatchRouteArchive(url:path,boundAccount:{try journal.binding()?.accountKey})
        XCTAssertEqual(try reopened.backgroundGrant(accountKey:key)?.epoch,epoch)
        XCTAssertTrue(try reopened.saveBackgroundGrant(grant(next,false,2000)))
        XCTAssertFalse(try reopened.saveBackgroundGrant(grant(epoch,true,1000)))
        XCTAssertEqual(try reopened.backgroundGrant(accountKey:key)?.enabled,false)
        try reopened.clearAccount(key,wipe:false)
        XCTAssertEqual(try reopened.backgroundGrant(accountKey:key)?.enabled,false)
        XCTAssertFalse(try reopened.saveBackgroundGrant(grant(epoch,true,1000)))
        try journal.clearAccount(key,wipeUnsent:false)
        XCTAssertThrowsError(try reopened.backgroundGrant(accountKey:key))
    }

    func testRecordIsAtomic() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 0)
        let before = try journal.pendingOutbox(limit: 100).count
        var m = machine()
        _ = try m.start(name: "x")
        let event = try m.log(set: set(1))
        journal.failAt = .afterEventInsert(index: 0)
        XCTAssertThrowsError(try journal.record(event, sessionState: m.state))
        let reopened = try WatchJournal(url: url)
        XCTAssertEqual(try reopened.pendingOutbox(limit: 100).count, before)
        XCTAssertEqual(try reopened.activeSession(accountKey: key)?.events.count, 1)
    }

    func testRecordRollsBackWhenItFailsAfterTheStateUpsertOrTheCompletedInsert() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 0)
        let before = try journal.pendingOutbox(limit: 100).count
        var m = machine()
        _ = try m.start(name: "x")
        let event = try m.log(set: set(1))
        let completed = try fixture("completed_workout")
        for point in [WatchJournal.FailurePoint.afterSessionUpsert, .afterCompletedEnqueue] {
            journal.failAt = point
            XCTAssertThrowsError(
                try journal.record(event, sessionState: m.state, completed: completed, commandId: "88888888-4444-4444-8444-00000000000c"))
            let reopened = try WatchJournal(url: url)
            XCTAssertEqual(try reopened.pendingOutbox(limit: 100).count, before, "\(point)")
            let active = try XCTUnwrap(reopened.activeSession(accountKey: key))
            XCTAssertEqual(active.events.count, 1, "\(point)")
            XCTAssertEqual(active.state.completedSets, 0, "\(point)")
            XCTAssertTrue(active.commandIds.isEmpty, "\(point)")
        }
    }

    func testMultiEventRecordIsAtomic() throws {
        let journal = try WatchJournal(url: url)
        var m = machine()
        let events = try m.start(
            name: "x",
            exercises: [ExerciseAddedPayload(exerciseId: "builtin.v1.synthetic-move-1", name: "Move", kind: "reps", position: 0)])
        XCTAssertEqual(events.count, 2)
        journal.failAt = .afterEventInsert(index: 0)
        XCTAssertThrowsError(try journal.record(events, sessionState: m.state))
        journal.failAt = nil
        let reopened = try WatchJournal(url: url)
        XCTAssertNil(try reopened.activeSession(accountKey: key))
        XCTAssertTrue(try reopened.pendingOutbox(limit: 100).isEmpty)
        try reopened.record(events, sessionState: m.state)
        XCTAssertEqual(try reopened.activeSession(accountKey: key)?.events.count, 2)
        XCTAssertEqual(try reopened.pendingOutbox(limit: 100).count, 2)
    }

    func testActiveSessionIsPerAccount() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 1)
        let other = String(repeating: "f", count: 64)
        XCTAssertNil(try journal.activeSession(accountKey: other))
        XCTAssertNotNil(try journal.activeSession(accountKey: key))
    }

    func testRestoredMachineContinuesTheSequenceWithoutReuse() throws {
        var journal: WatchJournal? = try WatchJournal(url: url)
        try recordSession(journal!, sets: 1)
        journal = nil
        let reopened = try WatchJournal(url: url)
        let active = try XCTUnwrap(reopened.activeSession(accountKey: key))
        var tick = 100
        var m = try SessionMachine(
            restoring: active.events, owner: "watch", accountKey: key, deviceId: "watch-installation-a",
            clock: { tick += 1; return Date(timeIntervalSince1970: 1_792_100_000 + TimeInterval(tick)) },
            timeZone: "Asia/Kolkata", appliedCommandIds: active.commandIds)
        XCTAssertEqual(m.status, "active")
        let next = try m.log(set: set(2))
        XCTAssertEqual(next.header.sequence, 2)
        XCTAssertEqual(Set(m.events.map { $0.header.sequence }).count, 3)
        XCTAssertEqual(next.header.sessionId, session)
        try reopened.record(next, sessionState: m.state)
        XCTAssertEqual(try reopened.activeSession(accountKey: key)?.state.completedSets, 2)
    }

    func testDuplicateLogAfterCorrectIsIgnoredAcrossReopen() throws {
        var journal: WatchJournal? = try WatchJournal(url: url)
        var m = machine()
        let start = try m.start(name: "x")
        try journal!.record(start, sessionState: m.state)
        let logId = "88888888-4444-4444-8444-00000000000a"
        let log = SessionCommand(sessionId: session, commandId: logId, command: "log_set", set: set(1))
        let e1 = try XCTUnwrap(m.apply(command: log))
        try journal!.record(e1, sessionState: m.state, commandId: logId)
        let fixId = "88888888-4444-4444-8444-00000000000b"
        let e2 = try XCTUnwrap(m.apply(
            command: SessionCommand(sessionId: session, commandId: fixId, command: "correct_set", set: SetValues(
                setId: set(1).setId, exerciseId: "builtin.v1.synthetic-move-1", position: 1, reps: 9, loadGrams: 60000))))
        try journal!.record(e2, sessionState: m.state, commandId: fixId)
        journal = nil

        let reopened = try WatchJournal(url: url)
        let active = try XCTUnwrap(reopened.activeSession(accountKey: key))
        XCTAssertEqual(active.commandIds, [logId, fixId])
        var restored = try SessionMachine(
            restoring: active.events, owner: "watch", accountKey: key, deviceId: "watch-installation-a",
            clock: { Date(timeIntervalSince1970: 1_792_100_000) }, timeZone: "Asia/Kolkata",
            appliedCommandIds: active.commandIds)
        XCTAssertNil(try restored.apply(command: log))
        XCTAssertEqual(restored.state.sets.first?.reps, 9)
        XCTAssertEqual(restored.events.count, 3)
    }

    func testReopenRestoresTheActiveSessionAndItsReplayedState() throws {
        var journal: WatchJournal? = try WatchJournal(url: url)
        let events = try recordSession(journal!, sets: 2)
        journal = nil
        let reopened = try WatchJournal(url: url)
        let restored = try XCTUnwrap(reopened.activeSession(accountKey: key))
        XCTAssertEqual(restored.events, events)
        XCTAssertEqual(restored.state, replay(events))
        XCTAssertEqual(restored.state.completedSets, 2)
    }

    func testDuplicateEventIdIsIgnored() throws {
        let journal = try WatchJournal(url: url)
        let events = try recordSession(journal, sets: 1)
        let count = try journal.pendingOutbox(limit: 100).count
        try journal.record(events[1], sessionState: replay(events))
        XCTAssertEqual(try journal.pendingOutbox(limit: 100).count, count)
        XCTAssertEqual(try journal.activeSession(accountKey: key)?.events.count, events.count)
    }

    func testAcknowledgeRemovesOnlyThatMessageAndIsIdempotent() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 2)
        let pending = try journal.pendingOutbox(limit: 100)
        XCTAssertEqual(pending.count, 3)
        let id = try XCTUnwrap(UUID(uuidString: pending[0].messageId))
        try journal.acknowledge(messageId: id)
        try journal.acknowledge(messageId: id)
        let left = try journal.pendingOutbox(limit: 100)
        XCTAssertEqual(left.map { $0.messageId }, pending.dropFirst().map { $0.messageId })
    }

    func testHealthForAnotherDateIsNil() throws {
        let journal = try WatchJournal(url: url)
        let snapshot = try fixture("health_snapshot")
        try journal.saveHealth(snapshot)
        XCTAssertNotNil(try journal.health(accountKey: key, forLocalDate: "2026-10-23"))
        XCTAssertNil(try journal.health(accountKey: key, forLocalDate: "2026-10-24"))
        // Reading another date deleted the stale row (cleared at local midnight).
        XCTAssertNil(try journal.health(accountKey: key, forLocalDate: "2026-10-23"))
    }

    func testSavingTodaysHealthDeletesOlderDates() throws {
        let journal = try WatchJournal(url: url)
        let old = try fixture("health_snapshot")
        try journal.saveHealth(old)
        guard case .healthSnapshot(_, let raw) = old.body else { return XCTFail("fixture") }
        var next = raw
        next["local_date"] = "2026-10-24"
        let newer = WatchMessage(
            messageId: UUID().uuidString.lowercased(), sentAtUtc: old.sentAtUtc, accountKey: key,
            body: .healthSnapshot(localDate: "2026-10-24", raw: next))
        try journal.saveHealth(newer)
        XCTAssertNotNil(try journal.health(accountKey: key, forLocalDate: "2026-10-24"))
        XCTAssertNil(try journal.health(accountKey: key, forLocalDate: "2026-10-23"))
    }

    func testClearAccountWithoutWipeKeepsUnsentOutbox() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 1)
        try journal.savePlans(fixture("plans_snapshot"))
        try journal.saveHealth(fixture("health_snapshot"))
        try journal.clearAccount(key, wipeUnsent: false)
        XCTAssertNil(try journal.plans(accountKey: key))
        XCTAssertNil(try journal.health(accountKey: key, forLocalDate: "2026-10-23"))
        XCTAssertEqual(try journal.pendingOutbox(limit: 100).count, 2)
        XCTAssertNotNil(try journal.activeSession(accountKey: key))
    }

    func testClearAccountWithWipeRemovesIt() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 1)
        try journal.clearAccount(key, wipeUnsent: true)
        XCTAssertTrue(try journal.pendingOutbox(limit: 100).isEmpty)
        XCTAssertNil(try journal.activeSession(accountKey: key))
    }

    func testOutboxSurvivesReopen() throws {
        var journal: WatchJournal? = try WatchJournal(url: url)
        try recordSession(journal!, sets: 1)
        try journal!.saveCompleted(fixture("completed_workout"))
        journal = nil
        let reopened = try WatchJournal(url: url)
        XCTAssertEqual(try reopened.pendingOutbox(limit: 100).count, 3)
    }

    func testBindingRoundTripsAndClearAccountRemovesItOnlyForItsKey() throws {
        let journal = try WatchJournal(url: url)
        XCTAssertNil(try journal.binding())
        try journal.saveBinding(TestMessages.binding(TestMessages.keyA, unit: "lb"))
        XCTAssertEqual(try journal.binding()?.accountKey, TestMessages.keyA)
        XCTAssertEqual(try journal.binding()?.unit, "lb")
        try journal.clearAccount(TestMessages.keyB, wipeUnsent: false)
        XCTAssertNotNil(try journal.binding())
        try journal.clearAccount(TestMessages.keyA, wipeUnsent: false)
        XCTAssertNil(try journal.binding())
    }

    func testJournalMigratesUserVersion2To8KeepingOutboxRows() throws {
        // A database written before the binding table existed.
        let old = try SQLiteDatabase(url: url)
        try old.execute("CREATE TABLE outbox(message_id TEXT PRIMARY KEY, account_key TEXT NOT NULL, json TEXT NOT NULL, created_at TEXT NOT NULL)")
        let message = try fixture("completed_workout")
        try old.execute(
            "INSERT INTO outbox(message_id, account_key, json, created_at) VALUES(?,?,?,?)",
            [.text(message.messageId.lowercased()), .text(message.accountKey),
             .text(String(decoding: try message.jsonData(), as: UTF8.self)), .text("2026-10-23T00:00:00Z")])
        try old.setUserVersion(2)

        let journal = try WatchJournal(url: url)
        XCTAssertEqual(try journal.pendingOutbox(limit: 10).count, 1)
        XCTAssertNil(try journal.binding())
        try journal.saveBinding(TestMessages.binding())
        XCTAssertEqual(try journal.binding()?.accountKey, TestMessages.keyA)
        let check = try SQLiteDatabase(url: url)
        XCTAssertEqual(try check.query("PRAGMA user_version").first?.first, .int(10))
    }

    func testJournalMigratesAVersion3BindingTableKeepingItsRow() throws {
        let old = try SQLiteDatabase(url: url)
        try old.execute("CREATE TABLE binding(slot INTEGER PRIMARY KEY CHECK(slot = 1), account_key TEXT NOT NULL, unit TEXT NOT NULL)")
        try old.execute("INSERT INTO binding(slot, account_key, unit) VALUES(1,?,?)", [.text(TestMessages.keyA), .text("lb")])
        try old.setUserVersion(3)

        let journal = try WatchJournal(url: url)
        XCTAssertEqual(try journal.binding()?.accountKey, TestMessages.keyA)
        XCTAssertEqual(try journal.binding()?.unit, "lb")
        XCTAssertEqual(try journal.bindingState()?.sentAtMs, 0)
        try journal.saveBinding(TestMessages.binding(TestMessages.keyA, unit: "kg", at: "2026-10-23T01:00:00.250Z"))
        XCTAssertEqual(try journal.bindingState()?.sentAtMs, 1_792_717_200_250)
    }

    func testClearedTombstoneKeepsTheNewestTimeAndSurvivesReopen() throws {
        var journal: WatchJournal? = try WatchJournal(url: url)
        XCTAssertNil(try journal!.clearedAt(TestMessages.keyA))
        try journal!.recordCleared(TestMessages.keyA, sentAtMs: 2_000)
        try journal!.recordCleared(TestMessages.keyA, sentAtMs: 1_000)
        journal = nil
        let reopened = try WatchJournal(url: url)
        XCTAssertEqual(try reopened.clearedAt(TestMessages.keyA), 2_000)
        XCTAssertNil(try reopened.clearedAt(TestMessages.keyB))
    }

    func testMigrationFromVersion4KeepsData() throws {
        let old = try SQLiteDatabase(url: url)
        try old.execute("CREATE TABLE binding(slot INTEGER PRIMARY KEY CHECK(slot = 1), account_key TEXT NOT NULL, unit TEXT NOT NULL, message_id TEXT NOT NULL DEFAULT '', sent_at_ms INTEGER NOT NULL DEFAULT 0)")
        try old.execute(
            "INSERT INTO binding(slot, account_key, unit, message_id, sent_at_ms) VALUES(1,?,?,?,?)",
            [.text(TestMessages.keyA), .text("lb"), .text("77777777-3333-4333-8333-000000000001"), .int(5)])
        try old.setUserVersion(4)

        let journal = try WatchJournal(url: url)
        XCTAssertEqual(try journal.binding()?.accountKey, TestMessages.keyA)
        XCTAssertEqual(try journal.bindingState()?.sentAtMs, 5)
        XCTAssertNil(try journal.lastReceivedMs())
        try journal.recordReceived(atMs: 1_234)
        XCTAssertEqual(try journal.lastReceivedMs(), 1_234)
        let check = try SQLiteDatabase(url: url)
        XCTAssertEqual(try check.query("PRAGMA user_version").first?.first, .int(10))
    }

    func testRecordedReceivedTimeKeepsTheLatestAndSurvivesReopen() throws {
        var journal: WatchJournal? = try WatchJournal(url: url)
        try journal!.recordReceived(atMs: 1_000)
        try journal!.recordReceived(atMs: 2_000)
        journal = nil
        let reopened = try WatchJournal(url: url)
        XCTAssertEqual(try reopened.lastReceivedMs(), 2_000)
    }

    func testClearAccountDeletesTheReceivedTimeOnlyForTheBoundKey() throws {
        let journal = try WatchJournal(url: url)
        try journal.saveBinding(TestMessages.binding(TestMessages.keyA))
        try journal.recordReceived(atMs: 1_000)
        try journal.clearAccount(TestMessages.keyB, wipeUnsent: false)
        XCTAssertEqual(try journal.lastReceivedMs(), 1_000)
        try journal.clearAccount(TestMessages.keyA, wipeUnsent: false)
        XCTAssertNil(try journal.lastReceivedMs())
    }

    // MARK: Pruning a binding the phone stopped refreshing

    private let dayMs: Int64 = 86_400_000
    private let receivedMs: Int64 = 1_792_000_000_000

    /// A bound account with plans, health and a received time.
    private func bindWithData(_ journal: WatchJournal) throws {
        try journal.saveBinding(TestMessages.binding(key))
        try journal.savePlans(fixture("plans_snapshot"))
        try journal.saveHealth(fixture("health_snapshot"))
        try journal.recordReceived(atMs: receivedMs)
    }

    func testBindingSilentFor91DaysIsDropped() throws {
        let journal = try WatchJournal(url: url)
        try bindWithData(journal)
        XCTAssertTrue(try journal.pruneStale(nowMs: receivedMs + 91 * dayMs))
        XCTAssertNil(try journal.binding())
        XCTAssertNil(try journal.plans(accountKey: key))
        XCTAssertNil(try journal.health(accountKey: key, forLocalDate: "2026-10-23"))
        XCTAssertNil(try journal.lastReceivedMs())
    }

    func testBindingSilentFor89DaysIsKept() throws {
        let journal = try WatchJournal(url: url)
        try bindWithData(journal)
        XCTAssertFalse(try journal.pruneStale(nowMs: receivedMs + 89 * dayMs))
        XCTAssertNotNil(try journal.binding())
        XCTAssertNotNil(try journal.plans(accountKey: key))
        XCTAssertNil(try journal.clearedAt(key))
        XCTAssertNotNil(try journal.health(accountKey: key, forLocalDate: "2026-10-23"))
    }

    func testNoPruneWithoutLastReceived() throws {
        let journal = try WatchJournal(url: url)
        try journal.saveBinding(TestMessages.binding(key))
        XCTAssertFalse(try journal.pruneStale(nowMs: receivedMs + 400 * dayMs))
        XCTAssertNotNil(try journal.binding())
    }

    func testNoPruneWithoutABinding() throws {
        let journal = try WatchJournal(url: url)
        try journal.recordReceived(atMs: receivedMs)
        XCTAssertFalse(try journal.pruneStale(nowMs: receivedMs + 400 * dayMs))
        XCTAssertEqual(try journal.lastReceivedMs(), receivedMs)
    }

    func testNoPruneDuringActiveSession() throws {
        let journal = try WatchJournal(url: url)
        try bindWithData(journal)
        try recordSession(journal, sets: 1)
        XCTAssertFalse(try journal.pruneStale(nowMs: receivedMs + 91 * dayMs))
        XCTAssertNotNil(try journal.binding())
        XCTAssertNotNil(try journal.plans(accountKey: key))
        XCTAssertNotNil(try journal.activeSession(accountKey: key))
    }

    func testUnsentWorkoutSurvivesPrune() throws {
        let journal = try WatchJournal(url: url)
        try bindWithData(journal)
        let message = try completedMessage()
        try journal.queueCompleted(message, sessionId: session)
        XCTAssertTrue(try journal.pruneStale(nowMs: receivedMs + 91 * dayMs))
        XCTAssertEqual(try journal.pendingCompleted(limit: 10).map(\.messageId), [message.messageId])
        let counts = try journal.waitingCounts(boundKey: nil)
        XCTAssertEqual(counts.thisAccount, 0)
        XCTAssertEqual(counts.otherAccounts, 1)
    }

    func testReplayAfterPruneIsIgnored() throws {
        let journal = try WatchJournal(url: url)
        let inbox = PhoneInbox(journal: journal)
        let binding = TestMessages.binding(key)
        let context: [String: Any] = ["account_binding": try TestMessages.json(binding)]
        let received = Date(timeIntervalSince1970: Double(receivedMs) / 1000)
        try inbox.receive(applicationContext: context, now: received)
        XCTAssertNotNil(try journal.binding())
        XCTAssertTrue(try journal.pruneStale(nowMs: receivedMs + 91 * dayMs))
        XCTAssertNil(try journal.binding())
        let ignoredBefore = inbox.ignoredCount
        try inbox.receive(applicationContext: context, now: received.addingTimeInterval(91 * 86_400))
        XCTAssertNil(try journal.binding())
        XCTAssertEqual(inbox.ignoredCount, ignoredBefore + 1)
    }

    func testTombstonesCappedAtTwenty() throws {
        let journal = try WatchJournal(url: url)
        for n in 1...25 { try journal.recordCleared("account-\(n)", sentAtMs: Int64(n)) }
        XCTAssertFalse(try journal.pruneStale(nowMs: receivedMs))
        for n in 1...5 { XCTAssertNil(try journal.clearedAt("account-\(n)"), "account-\(n)") }
        for n in 6...25 { XCTAssertEqual(try journal.clearedAt("account-\(n)"), Int64(n)) }
    }

    func testCapKeepsTheTombstoneJustWrittenEvenWhenItIsTheOldest() throws {
        let journal = try WatchJournal(url: url)
        let inbox = PhoneInbox(journal: journal)
        let context: [String: Any] = ["account_binding": try TestMessages.json(TestMessages.binding(key))]
        let received = Date(timeIntervalSince1970: Double(receivedMs) / 1000)
        try inbox.receive(applicationContext: context, now: received)
        let sentAt = try XCTUnwrap(try journal.bindingState()).sentAtMs
        for n in 1...20 { try journal.recordCleared("other-\(n)", sentAtMs: sentAt + Int64(n)) }
        XCTAssertTrue(try journal.pruneStale(nowMs: receivedMs + 91 * dayMs))
        XCTAssertEqual(try journal.clearedAt(key), sentAt)
        XCTAssertNil(try journal.clearedAt("other-1"))
        for n in 2...20 { XCTAssertEqual(try journal.clearedAt("other-\(n)"), sentAt + Int64(n)) }
        let ignoredBefore = inbox.ignoredCount
        try inbox.receive(applicationContext: context, now: received.addingTimeInterval(91 * 86_400))
        XCTAssertNil(try journal.binding())
        XCTAssertEqual(inbox.ignoredCount, ignoredBefore + 1)
    }

    func testPruneRecordsTheBindingsSendTimeAsTheTombstone() throws {
        let journal = try WatchJournal(url: url)
        try bindWithData(journal)
        let sentAt = try XCTUnwrap(try journal.bindingState()).sentAtMs
        XCTAssertTrue(try journal.pruneStale(nowMs: receivedMs + 91 * dayMs))
        XCTAssertEqual(try journal.clearedAt(key), sentAt)
    }

    // MARK: Version 6 (delivery state and a filtered outbox)

    private func completedMessage(key: String? = nil, id: String = UUID().uuidString.lowercased()) throws -> WatchMessage {
        let base = try fixture("completed_workout")
        return WatchMessage(messageId: id, sentAtUtc: base.sentAtUtc, accountKey: key ?? self.key, body: base.body)
    }

    private func count(_ table: String, session: String? = nil) throws -> Int {
        let check = try SQLiteDatabase(url: url)
        let rows: [[SQLValue]]
        if let session {
            rows = try check.query("SELECT COUNT(*) FROM \(table) WHERE session_id = ?", [.text(session)])
        } else {
            rows = try check.query("SELECT COUNT(*) FROM \(table)")
        }
        guard case .int(let n)? = rows.first?.first else { return -1 }
        return Int(n)
    }

    private func delivery(_ sessionId: String) throws -> String? {
        let check = try SQLiteDatabase(url: url)
        let rows = try check.query("SELECT delivery FROM sessions WHERE session_id = ?", [.text(sessionId)])
        guard case .text(let text)? = rows.first?.first else { return nil }
        return text
    }

    private func columns(_ table: String) throws -> [String] {
        try SQLiteDatabase(url: url).query("PRAGMA table_info(\(table))").compactMap { row in
            guard row.count > 1, case .text(let name) = row[1] else { return nil }
            return name
        }
    }

    /// A finished session (completed, not queued) with one logged set.
    private func recordFinishedSession(_ journal: WatchJournal) throws {
        var m = machine()
        var events = try m.start(name: "Synthetic push day")
        events.append(try m.log(set: set(1)))
        events.append(try m.complete())
        try journal.record(events, sessionState: replay(events))
    }

    func testVersion6AddsColumnsAndKeepsRows() throws {
        let old = try SQLiteDatabase(url: url)
        try old.execute("CREATE TABLE outbox(message_id TEXT PRIMARY KEY, account_key TEXT NOT NULL, json TEXT NOT NULL, created_at TEXT NOT NULL)")
        try old.execute("CREATE TABLE sessions(session_id TEXT PRIMARY KEY, account_key TEXT NOT NULL, status TEXT NOT NULL, state_json TEXT NOT NULL)")
        try old.execute("CREATE TABLE binding(slot INTEGER PRIMARY KEY CHECK(slot = 1), account_key TEXT NOT NULL, unit TEXT NOT NULL, message_id TEXT NOT NULL DEFAULT '', sent_at_ms INTEGER NOT NULL DEFAULT 0)")
        try old.execute(
            "INSERT INTO binding(slot, account_key, unit, message_id, sent_at_ms) VALUES(1,?,?,?,?)",
            [.text(TestMessages.keyA), .text("kg"), .text("77777777-3333-4333-8333-000000000001"), .int(5)])
        let message = try completedMessage()
        try old.execute(
            "INSERT INTO outbox(message_id, account_key, json, created_at) VALUES(?,?,?,?)",
            [.text(message.messageId), .text(message.accountKey),
             .text(String(decoding: try message.jsonData(), as: UTF8.self)), .text("2026-10-23T00:00:00Z")])
        try old.setUserVersion(5)

        let journal = try WatchJournal(url: url)
        XCTAssertEqual(try journal.binding()?.accountKey, TestMessages.keyA)
        XCTAssertEqual(try journal.pendingOutbox(limit: 10).count, 1)
        // The old row's type is filled in, so it counts as a queued completed workout.
        XCTAssertEqual(try journal.pendingCompleted(limit: 10).count, 1)
        let check = try SQLiteDatabase(url: url)
        XCTAssertEqual(try check.query("PRAGMA user_version").first?.first, .int(10))
        XCTAssertTrue(try columns("outbox").contains("type"))
        XCTAssertTrue(try columns("outbox").contains("session_id"))
        XCTAssertTrue(try columns("sessions").contains("delivery"))
        XCTAssertTrue(try columns("sessions").contains("template_json"))
    }

    func testVersion7AddsCommandResultColumnsAndKeepsAppliedCommands() throws {
        // A version 6 database: applied_commands has only its two key columns.
        let old = try SQLiteDatabase(url: url)
        try old.execute("CREATE TABLE applied_commands(session_id TEXT NOT NULL, command_id TEXT NOT NULL, PRIMARY KEY(session_id, command_id))")
        let commandId = "88888888-4444-4444-8444-000000000001"
        try old.execute("INSERT INTO applied_commands(session_id, command_id) VALUES(?,?)", [.text(session), .text(commandId)])
        try old.setUserVersion(6)

        let journal = try WatchJournal(url: url)
        let check = try SQLiteDatabase(url: url)
        XCTAssertEqual(try check.query("PRAGMA user_version").first?.first, .int(10))
        for column in ["result", "reason", "applied_at_ms"] {
            XCTAssertTrue(try columns("applied_commands").contains(column), column)
        }
        // The old row stays and counts as applied.
        let found = try XCTUnwrap(try journal.commandResult(sessionId: session, commandId: commandId))
        XCTAssertEqual(found.result, "applied")
        XCTAssertNil(found.reason)
    }

    func testRejectedCommandIsStoredOnceAndListedInOrder() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 0)
        let a = "88888888-4444-4444-8444-00000000000a"
        let b = "88888888-4444-4444-8444-00000000000b"
        try journal.recordCommand(sessionId: session, commandId: a, result: "rejected", reason: "unknown_set")
        try journal.recordCommand(sessionId: session, commandId: b, result: "applied", reason: nil)
        try journal.recordCommand(sessionId: session, commandId: a.uppercased(), result: "applied", reason: nil)
        let log = try journal.commandLog(sessionId: session)
        XCTAssertEqual(log.map { $0.commandId }, [a, b])
        XCTAssertEqual(log.map { $0.result }, ["rejected", "applied"])
        XCTAssertEqual(log.first?.reason, "unknown_set")
    }

    func testAbandonedSessionDropsItsCommandRows() throws {
        let journal = try WatchJournal(url: url)
        var m = machine()
        var events = try m.start(name: "Synthetic push day")
        try journal.record(events, sessionState: replay(events))
        try journal.recordCommand(sessionId: session, commandId: "88888888-4444-4444-8444-00000000000a", result: "applied", reason: nil)
        events = [try m.abandon()]
        try journal.record(events, sessionState: m.state, commandId: "88888888-4444-4444-8444-00000000000c")
        XCTAssertTrue(try journal.commandLog(sessionId: session).isEmpty)
    }

    func testCompletedSessionKeepsItsCommandRowsUntilTheAck() throws {
        let journal = try WatchJournal(url: url)
        var m = machine()
        var events = try m.start(name: "Synthetic push day")
        events.append(try m.log(set: set(1)))
        try journal.record(events, sessionState: replay(events))
        let finish = "88888888-4444-4444-8444-00000000000c"
        let done = try m.complete()
        try journal.record([done], sessionState: m.state, commandId: finish)
        XCTAssertEqual(try journal.commandLog(sessionId: session).map { $0.commandId }, [finish])
        let message = try completedMessage()
        try journal.queueCompleted(message, sessionId: session)
        _ = try journal.applyAck(ackedMessageId: message.messageId, result: "stored")
        XCTAssertTrue(try journal.commandLog(sessionId: session).isEmpty)
    }

    func testSaveTemplateWithCommandIdIsOneTransaction() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 0)
        let id = "88888888-4444-4444-8444-00000000000d"
        try journal.saveTemplate(sessionId: session, json: "{\"name\":\"x\"}", commandId: id)
        XCTAssertEqual(try journal.template(sessionId: session), "{\"name\":\"x\"}")
        XCTAssertEqual(try journal.commandResult(sessionId: session, commandId: id)?.result, "applied")
    }

    func testPendingCompletedSkipsEventMessages() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 1)
        XCTAssertEqual(try journal.pendingOutbox(limit: 10).count, 2)
        try journal.queueCompleted(try completedMessage(), sessionId: session)
        XCTAssertEqual(try journal.pendingCompleted(limit: 10).map(\.type), ["completed_workout"])
    }

    func testStoredAckClearsSessionOutboxAndEvents() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 1)
        let message = try completedMessage()
        try journal.queueCompleted(message, sessionId: session)
        let effect = try journal.applyAck(ackedMessageId: message.messageId.uppercased(), result: "stored")
        XCTAssertEqual(effect, .delivered(sessionId: session))
        XCTAssertTrue(try journal.pendingOutbox(limit: 50).isEmpty)
        XCTAssertEqual(try count("events", session: session), 0)
        XCTAssertEqual(try delivery(session), "delivered")
    }

    func testDuplicateAckCountsAsDelivered() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 1)
        let message = try completedMessage()
        try journal.queueCompleted(message, sessionId: session)
        XCTAssertEqual(try journal.applyAck(ackedMessageId: message.messageId, result: "duplicate"), .delivered(sessionId: session))
        XCTAssertEqual(try delivery(session), "delivered")
    }

    func testRejectedAckMarksRejected() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 1)
        let message = try completedMessage()
        try journal.queueCompleted(message, sessionId: session)
        XCTAssertEqual(try journal.applyAck(ackedMessageId: message.messageId, result: "rejected"), .rejected(sessionId: session))
        XCTAssertEqual(try delivery(session), "rejected")
        XCTAssertTrue(try journal.pendingOutbox(limit: 50).isEmpty)
        XCTAssertEqual(try count("events", session: session), 0)
    }

    func testAckForUnknownMessageIsIgnored() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 1)
        let outboxBefore = try count("outbox")
        let eventsBefore = try count("events")
        XCTAssertNil(try journal.applyAck(ackedMessageId: "77777777-3333-4333-8333-0000000000ff", result: "stored"))
        XCTAssertEqual(try count("outbox"), outboxBefore)
        XCTAssertEqual(try count("events"), eventsBefore)
    }

    func testSecondAckChangesNothing() throws {
        let journal = try WatchJournal(url: url)
        try recordSession(journal, sets: 1)
        let message = try completedMessage()
        try journal.queueCompleted(message, sessionId: session)
        XCTAssertNotNil(try journal.applyAck(ackedMessageId: message.messageId, result: "stored"))
        XCTAssertNil(try journal.applyAck(ackedMessageId: message.messageId, result: "stored"))
        XCTAssertEqual(try delivery(session), "delivered")
    }

    func testAbandonDropsQueuedEventMessages() throws {
        let journal = try WatchJournal(url: url)
        var m = machine()
        var events = try m.start(name: "x")
        try journal.record(events, sessionState: replay(events))
        let log = try m.log(set: set(1))
        events.append(log)
        try journal.record(log, sessionState: replay(events))
        XCTAssertGreaterThan(try count("outbox", session: session), 0)
        let abandon = try m.abandon()
        events.append(abandon)
        try journal.record(abandon, sessionState: replay(events))
        XCTAssertEqual(try count("outbox", session: session), 0)
    }

    func testQueueCompletedIsIdempotent() throws {
        let journal = try WatchJournal(url: url)
        try recordFinishedSession(journal)
        let message = try completedMessage()
        try journal.queueCompleted(message, sessionId: session)
        try journal.queueCompleted(message, sessionId: session)
        XCTAssertEqual(try journal.pendingCompleted(limit: 10).count, 1)
        XCTAssertEqual(try delivery(session), "queued")
    }

    func testQueueCompletedAfterDeliveryDoesNotRequeueTheState() throws {
        let journal = try WatchJournal(url: url)
        try recordFinishedSession(journal)
        let message = try completedMessage()
        try journal.queueCompleted(message, sessionId: session)
        _ = try journal.applyAck(ackedMessageId: message.messageId, result: "stored")
        try journal.queueCompleted(message, sessionId: session)
        XCTAssertEqual(try delivery(session), "delivered")
    }

    func testWaitingCountsSplitByAccount() throws {
        let journal = try WatchJournal(url: url)
        try journal.queueCompleted(try completedMessage(key: TestMessages.keyA), sessionId: session)
        try journal.queueCompleted(try completedMessage(key: TestMessages.keyB), sessionId: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2")
        let split = try journal.waitingCounts(boundKey: TestMessages.keyA)
        XCTAssertEqual(split.thisAccount, 1)
        XCTAssertEqual(split.otherAccounts, 1)
        let none = try journal.waitingCounts(boundKey: nil)
        XCTAssertEqual(none.thisAccount, 0)
        XCTAssertEqual(none.otherAccounts, 2)
    }

    func testSessionsAwaitingQueue() throws {
        let journal = try WatchJournal(url: url)
        try recordFinishedSession(journal)
        XCTAssertEqual(try journal.sessionsAwaitingQueue(accountKey: key), [session])
        XCTAssertEqual(try journal.sessionsAwaitingQueue(accountKey: TestMessages.keyB), [])
        try journal.queueCompleted(try completedMessage(), sessionId: session)
        XCTAssertEqual(try journal.sessionsAwaitingQueue(accountKey: key), [])
    }

    func testTemplateIsWrittenWithTheStartEvents() throws {
        let journal = try WatchJournal(url: url)
        var m = machine()
        let events = try m.start(name: "x")
        try journal.record(events, sessionState: replay(events), template: "{\"name\":\"x\"}")
        XCTAssertEqual(try journal.template(sessionId: session), "{\"name\":\"x\"}")
        XCTAssertEqual(try journal.activeSession(accountKey: key)?.sessionId, session)

        let otherDir = dir.appendingPathComponent("b")
        try FileManager.default.createDirectory(at: otherDir, withIntermediateDirectories: true)
        let failing = try WatchJournal(url: otherDir.appendingPathComponent("j.sqlite"))
        failing.failAt = .afterSessionUpsert
        XCTAssertThrowsError(try failing.record(events, sessionState: replay(events), template: "{}"))
        XCTAssertNil(try failing.template(sessionId: session))
    }

    func testSaveTemplateReplacesTheStoredTemplate() throws {
        let journal = try WatchJournal(url: url)
        var m = machine()
        let events = try m.start(name: "x")
        try journal.record(events, sessionState: replay(events), template: "{\"a\":1}")
        try journal.saveTemplate(sessionId: session, json: "{\"a\":2}")
        XCTAssertEqual(try journal.template(sessionId: session), "{\"a\":2}")
    }

    // MARK: Stage 5b: follower row and workout_link outbox

    private let phoneWorkout = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
    private let hkWorkout = "cccccccc-cccc-4ccc-8ccc-cccccccccccc"

    private func linkMessage(
        workoutId: String? = nil, key: String? = nil, id: String = UUID().uuidString.lowercased()
    ) -> WatchMessage {
        WatchMessage(
            messageId: id, sentAtUtc: "2026-10-23T11:00:00Z", accountKey: key ?? self.key,
            body: .workoutLink(workoutId: workoutId ?? phoneWorkout, healthkitWorkoutUuid: hkWorkout))
    }

    func testVersion8AddsFollowerAndLinkTablesAndKeepsRows() throws {
        // A version 7 database with a queued completed workout and a command row.
        let old = try SQLiteDatabase(url: url)
        try old.execute("CREATE TABLE outbox(message_id TEXT PRIMARY KEY, account_key TEXT NOT NULL, json TEXT NOT NULL, created_at TEXT NOT NULL, type TEXT NOT NULL DEFAULT '', session_id TEXT NOT NULL DEFAULT '')")
        try old.execute("CREATE TABLE applied_commands(session_id TEXT NOT NULL, command_id TEXT NOT NULL, result TEXT NOT NULL DEFAULT 'applied', reason TEXT, applied_at_ms INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(session_id, command_id))")
        let message = try completedMessage()
        try old.execute(
            "INSERT INTO outbox(message_id, account_key, json, created_at, type, session_id) VALUES(?,?,?,?,?,?)",
            [.text(message.messageId), .text(message.accountKey),
             .text(String(decoding: try message.jsonData(), as: UTF8.self)), .text("2026-10-23T00:00:00Z"),
             .text("completed_workout"), .text(session)])
        let commandId = "88888888-4444-4444-8444-000000000001"
        try old.execute("INSERT INTO applied_commands(session_id, command_id) VALUES(?,?)", [.text(session), .text(commandId)])
        try old.setUserVersion(7)

        let journal = try WatchJournal(url: url)
        let check = try SQLiteDatabase(url: url)
        XCTAssertEqual(try check.query("PRAGMA user_version").first?.first, .int(10))
        XCTAssertEqual(try journal.pendingCompleted(limit: 10).count, 1)
        XCTAssertNotNil(try journal.commandResult(sessionId: session, commandId: commandId))
        XCTAssertNil(try journal.follower())
        XCTAssertTrue(try journal.pendingLinks(limit: 10).isEmpty)
        XCTAssertTrue(try columns("follower").contains("joined_at_ms"))
    }

    func testFollowerRowSurvivesReopenAndIsReplacedByTheNext() throws {
        var journal: WatchJournal? = try WatchJournal(url: url)
        try journal!.saveFollower(sessionId: phoneWorkout, accountKey: key, joinedAtMs: 1_000, phase: "following")
        journal = nil
        let reopened = try WatchJournal(url: url)
        let row = try XCTUnwrap(try reopened.follower())
        XCTAssertEqual(row.sessionId, phoneWorkout)
        XCTAssertEqual(row.accountKey, key)
        XCTAssertEqual(row.joinedAtMs, 1_000)
        XCTAssertEqual(row.phase, "following")
        try reopened.saveFollower(sessionId: session, accountKey: key, joinedAtMs: 2_000, phase: "finishing")
        XCTAssertEqual(try reopened.follower()?.sessionId, session)
        XCTAssertEqual(try reopened.follower()?.phase, "finishing")
        try reopened.clearFollower()
        XCTAssertNil(try reopened.follower())
    }

    func testWorkoutLinkIsQueuedOncePerWorkoutIdAndSurvivesReopen() throws {
        var journal: WatchJournal? = try WatchJournal(url: url)
        try journal!.saveFollower(sessionId: phoneWorkout, accountKey: key, joinedAtMs: 1, phase: "finishing")
        XCTAssertTrue(try journal!.queueWorkoutLink(linkMessage()))
        // The follower row goes in the same transaction.
        XCTAssertNil(try journal!.follower())
        // A second message for the same workout is not queued.
        XCTAssertFalse(try journal!.queueWorkoutLink(linkMessage()))
        journal = nil
        let reopened = try WatchJournal(url: url)
        let pending = try reopened.pendingLinks(limit: 10)
        XCTAssertEqual(pending.count, 1)
        guard case .workoutLink(let workoutId, let hk) = pending[0].body else { return XCTFail("not a link") }
        XCTAssertEqual(workoutId, phoneWorkout)
        XCTAssertEqual(hk, hkWorkout)
        XCTAssertFalse(try reopened.queueWorkoutLink(linkMessage()))
        XCTAssertEqual(try reopened.pendingLinks(limit: 10).count, 1)
    }

    func testLinkAckRemovesItAndItIsNotQueuedAgain() throws {
        let journal = try WatchJournal(url: url)
        let message = linkMessage()
        XCTAssertTrue(try journal.queueWorkoutLink(message))
        XCTAssertEqual(try journal.queuedLinkAccountKey(messageId: message.messageId.uppercased()), key)
        let effect = try journal.applyAck(ackedMessageId: message.messageId.uppercased(), result: "stored")
        XCTAssertEqual(effect, .linked(workoutId: phoneWorkout))
        XCTAssertTrue(try journal.pendingLinks(limit: 10).isEmpty)
        XCTAssertNil(try journal.queuedLinkAccountKey(messageId: message.messageId))
        XCTAssertFalse(try journal.queueWorkoutLink(linkMessage()), "an acked link is not queued again")
        XCTAssertNil(try journal.applyAck(ackedMessageId: message.messageId, result: "stored"))
    }

    func testRejectedAndDuplicateLinkAcksAlsoSettleIt() throws {
        let journal = try WatchJournal(url: url)
        let a = linkMessage()
        let otherWorkout = "dddddddd-dddd-4ddd-8ddd-dddddddddddd"
        let b = linkMessage(workoutId: otherWorkout)
        XCTAssertTrue(try journal.queueWorkoutLink(a))
        XCTAssertTrue(try journal.queueWorkoutLink(b))
        XCTAssertEqual(try journal.applyAck(ackedMessageId: a.messageId, result: "duplicate"), .linked(workoutId: phoneWorkout))
        XCTAssertEqual(try journal.applyAck(ackedMessageId: b.messageId, result: "rejected"), .linked(workoutId: otherWorkout))
        XCTAssertTrue(try journal.pendingLinks(limit: 10).isEmpty)
    }

    func testPendingCompletedAndPendingOutboxKeepLinksApart() throws {
        let journal = try WatchJournal(url: url)
        try journal.queueCompleted(try completedMessage(), sessionId: session)
        XCTAssertTrue(try journal.queueWorkoutLink(linkMessage()))
        XCTAssertEqual(try journal.pendingCompleted(limit: 10).map(\.type), ["completed_workout"])
        XCTAssertEqual(try journal.pendingLinks(limit: 10).map(\.type), ["workout_link"])
    }

    func testClearAccountWithWipeRemovesItsFollowerAndLinks() throws {
        let journal = try WatchJournal(url: url)
        try journal.saveFollower(sessionId: phoneWorkout, accountKey: key, joinedAtMs: 1, phase: "following")
        XCTAssertTrue(try journal.queueWorkoutLink(linkMessage()))
        try journal.saveFollower(sessionId: phoneWorkout, accountKey: key, joinedAtMs: 1, phase: "following")
        try journal.clearAccount(key, wipeUnsent: false)
        XCTAssertNotNil(try journal.follower(), "an unwiped clear keeps unsent work")
        XCTAssertEqual(try journal.pendingLinks(limit: 10).count, 1)
        try journal.clearAccount(key, wipeUnsent: true)
        XCTAssertNil(try journal.follower())
        XCTAssertTrue(try journal.pendingLinks(limit: 10).isEmpty)
    }

    func testAnotherAccountsFollowerRowSurvivesAWipe() throws {
        let journal = try WatchJournal(url: url)
        try journal.saveFollower(sessionId: phoneWorkout, accountKey: TestMessages.keyB, joinedAtMs: 1, phase: "following")
        try journal.clearAccount(TestMessages.keyA, wipeUnsent: true)
        XCTAssertNotNil(try journal.follower())
    }

    func testNoPruneWhileFollowing() throws {
        let journal = try WatchJournal(url: url)
        try journal.saveBinding(TestMessages.binding())
        try journal.recordReceived(atMs: 1_000)
        try journal.saveFollower(sessionId: phoneWorkout, accountKey: TestMessages.keyA, joinedAtMs: 1, phase: "following")
        XCTAssertFalse(try journal.pruneStale(nowMs: 1_000 + 91 * 86_400_000))
        XCTAssertNotNil(try journal.binding())
    }
}
