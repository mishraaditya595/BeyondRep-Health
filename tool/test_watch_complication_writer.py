"""Source pins for the Apple Watch app side of the complications (#83 PR 4):
the app writes the protected snapshot file, opens complication links and shows
the Recovery screen. The Swift behaviour itself runs on macOS CI."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ROOT / "apps" / "watch_os" / "Sources"
APP_MODEL = (SOURCES / "App" / "AppModel.swift").read_text(encoding="utf-8")
ROOT_VIEW = (SOURCES / "Features" / "Root" / "RootView.swift").read_text(encoding="utf-8")
RECOVERY = SOURCES / "Features" / "Detail" / "RecoveryDetailView.swift"


def body_of(source: str, signature: str) -> str:
    """The text of the function that starts at `signature`, up to its closing brace."""
    start = source.index(signature)
    depth = 0
    for index in range(source.index("{", start), len(source)):
        if source[index] == "{":
            depth += 1
        elif source[index] == "}":
            depth -= 1
            if depth == 0:
                return source[start : index + 1]
    raise AssertionError(signature)


def body_of_comment(source: str, signature: str) -> str:
    """The /// doc comment right above `signature`."""
    lines = source[: source.index(signature)].rstrip(" ").split("\n")[:-1]
    comment = []
    for line in reversed(lines):
        if not line.strip().startswith("///"):
            break
        comment.insert(0, line.strip()[3:].strip())
    return " ".join(comment)


class WatchComplicationBackgroundRefreshTest(unittest.TestCase):
    """Complications must move without the app being opened (the file is only rewritten
    by a health read, so the app has to wake in the background to read)."""

    APP = (SOURCES / "App" / "BeyondRepWatchApp.swift").read_text(encoding="utf-8")
    READER = (SOURCES / "HealthKit" / "HealthGlanceReader.swift").read_text(encoding="utf-8")

    def test_refresh_task_rereads_health_and_schedules_the_next(self):
        handler = body_of(self.APP, "func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>)")
        self.assertIn("WKApplicationRefreshBackgroundTask", handler)
        self.assertIn("backgroundHealthRefresh()", handler)
        self.assertIn("scheduleRefresh()", handler)
        self.assertIn("setTaskCompletedWithSnapshot", handler)
        self.assertIn("scheduleBackgroundRefresh", self.APP)
        self.assertIn("BackgroundRefreshPlan.nextDate", self.APP)

    def test_launch_schedules_the_refresh_and_observes_health(self):
        launch = body_of(self.APP, "func applicationDidFinishLaunching()")
        self.assertIn("scheduleRefresh()", launch)
        self.assertIn("startBackgroundHealth()", launch)

    def test_refresh_task_expires_cleanly_and_keeps_connectivity_tasks_until_delivered(self):
        handler = body_of(self.APP, "func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>)")
        self.assertIn("expirationHandler", handler)
        self.assertIn("WKWatchConnectivityRefreshBackgroundTask", handler)
        self.assertIn("hasContentPending", handler)

    def test_healthkit_background_delivery_covers_the_glance_types(self):
        for needle in ("HKObserverQuery", "enableBackgroundDelivery", ".stepCount", ".sleepAnalysis",
                       ".heartRateVariabilitySDNN", ".restingHeartRate"):
            self.assertIn(needle, self.READER)
        self.assertIn("finish.call()", self.READER)
        self.assertIn("completion()", self.READER)  # also on the error path
        entitlements = (SOURCES.parent / "BeyondRepWatch.entitlements").read_text(encoding="utf-8")
        self.assertIn("com.apple.developer.healthkit.background-delivery", entitlements)

    def test_background_reads_share_one_in_flight_task(self):
        body = body_of(APP_MODEL, "func backgroundHealthRefresh()")
        self.assertIn("backgroundRead", body)
        self.assertIn("running.value", body)
        task = body_of(self.APP, "func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>)")
        self.assertIn("backgroundHealthRefresh()", task)
        self.assertIn("startBackgroundHealth()", body_of(APP_MODEL, "func homeAppeared()"))


class WatchComplicationRefreshChainTest(unittest.TestCase):
    """The background refresh chain must not break (fresh-watch-complications plan): the next
    refresh is asked for before the read, each task completes exactly once, and a
    WatchConnectivity wake re-reads health."""

    APP = (SOURCES / "App" / "BeyondRepWatchApp.swift").read_text(encoding="utf-8")
    HANDLER = body_of(APP, "func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>)")

    def branch(self, start: str, end: str) -> str:
        begin = self.HANDLER.index(start)
        return self.HANDLER[begin : self.HANDLER.index(end, begin)]

    def refresh_branch(self) -> str:
        return self.branch("task is WKApplicationRefreshBackgroundTask",
                           "task is WKWatchConnectivityRefreshBackgroundTask")

    def connectivity_branch(self) -> str:
        return self.branch("task is WKWatchConnectivityRefreshBackgroundTask", "} else {")

    def test_refresh_task_schedules_the_next_one_before_reading(self):
        branch = self.refresh_branch()
        self.assertLess(branch.index("scheduleRefresh()"), branch.index("backgroundHealthRefresh()"))

    def test_connectivity_task_rereads_health_after_the_transfers(self):
        branch = self.connectivity_branch()
        self.assertIn("hasContentPending", branch)
        self.assertLess(branch.index("hasContentPending"), branch.index("backgroundHealthRefresh()"))

    def test_both_tasks_complete_once_through_the_guard(self):
        done = "if completion.claim() { task.setTaskCompletedWithSnapshot(false) }"
        for branch in (self.refresh_branch(), self.connectivity_branch()):
            self.assertIn("let completion = TaskCompletion()", branch)
            # Both the expiration handler and the normal end, and nothing else, complete the task.
            self.assertEqual(branch.count("setTaskCompletedWithSnapshot"), 2)
            self.assertEqual(branch.count(done), 2)
            handler = branch[branch.index("expirationHandler = {"):]
            self.assertTrue(handler.startswith("expirationHandler = {\n" + " " * 20 + done), handler[:120])
            self.assertLess(branch.index("backgroundHealthRefresh()"), branch.rindex(done))
        guard = body_of(self.APP, "final class TaskCompletion")
        self.assertIn("guard !done else { return false }", guard)
        self.assertIn("lock.lock()", guard)


class WatchStepsBaselineTest(unittest.TestCase):
    """The watch's steps at the phone's as_of_utc (the baseline) is read with the steps, so the
    complication adds the watch's steps since the phone counted."""

    READER = (SOURCES / "HealthKit" / "HealthGlanceReader.swift").read_text(encoding="utf-8")

    def test_reader_reads_the_baseline_at_the_phone_count(self):
        read = body_of(self.READER, "func read(now: Date, timeZone: TimeZone, phoneAsOfUtc: String?)")
        self.assertRegex(read, r"WatchHealthDerivation\.stepsBaselineEnd\(\s*phoneAsOfUtc: phoneAsOfUtc")
        self.assertIn("stepCount(from: midnight, upTo: baselineEnd)", read)
        self.assertIn("stepsBaseline:", read)
        # A failed baseline read adds no failed field: only the steps query can fail the steps.
        self.assertEqual(read.count("failed.insert(.steps)"), 1)

    def test_model_passes_todays_phone_count_time(self):
        refresh = body_of(APP_MODEL, "func refreshWatchHealth()")
        self.assertIn("let phoneAsOf = phoneHealthAsOf(now: now)", refresh)
        self.assertIn("read(now: now, timeZone: .current, phoneAsOfUtc: phoneAsOf)", refresh)
        # A failed baseline query keeps the held baseline for the same phone count.
        self.assertIn(
            "before.updated(accountKey: key, read: read.health, failed: read.failed, phoneAsOfUtc: phoneAsOf)",
            refresh)
        helper = body_of(APP_MODEL, "private func phoneHealthAsOf(now: Date)")
        self.assertIn("healthBody(accountKey: key, now: now)", helper)
        self.assertIn('["as_of_utc"] as? String', helper)

    def test_a_received_phone_count_starts_a_read(self):
        self.assertIn("refreshWatchHealth()", body_of(APP_MODEL, "func receive(applicationContext: [String: Any])"))
        user_info = body_of(APP_MODEL, "func receive(userInfo: [String: Any])")
        self.assertIn("phoneHealthAsOf(now: Date())", user_info)
        self.assertIn("refreshWatchHealth()", user_info)


class WatchComplicationReloadBudgetTest(unittest.TestCase):
    """watchOS gives each widget kind a daily budget of background reloads (about 40 to 70 a
    day; reloads while the app is in the foreground are free). Steps change on most background
    reads, so reloading on every write spent the budget by evening and the face froze overnight.
    Only the kinds whose content changed become pending (ComplicationRefresh.changedKinds), and
    the persisted ComplicationReloadGate decides which pending kinds reload now (both tested in
    XCTest)."""

    WIDGETS = (SOURCES / "Widgets" / "ComplicationWidgets.swift").read_text(encoding="utf-8")
    PROVIDER = (SOURCES / "Widgets" / "ComplicationProvider.swift").read_text(encoding="utf-8")
    CONTENT = (SOURCES.parent / "Packages" / "BeyondRepWatchCore" / "Sources" / "BeyondRepWatchCore"
               / "Complication" / "WatchWidgetContent.swift").read_text(encoding="utf-8")

    def test_publish_marks_only_the_kinds_that_changed(self):
        publish = body_of(APP_MODEL, "private func publishComplications()")
        self.assertIn("let previous = store.read()", publish)
        self.assertLess(publish.index("let previous = store.read()"), publish.index("store.update(snapshot)"))
        self.assertIn("let wrote = (try? store.update(snapshot)) == true", publish)
        # Nothing changed when the file did not change, so nothing new becomes pending.
        self.assertIn(
            "var changed = wrote\n"
            "            ? ComplicationRefresh.changedKinds(old: previous, new: snapshot, now: now, timeZone: .current) : []",
            publish)
        # Urgent compares against what the face last showed (the gate), not only the earlier file.
        self.assertIn(
            "var urgent = wrote\n"
            "            ? ComplicationRefresh.urgentKinds(\n"
            "                old: previous, new: snapshot, now: now, timeZone: .current, gate: gate) : []",
            publish)
        self.assertLess(publish.index("let gate = gateStore.read()"), publish.index("ComplicationRefresh.urgentKinds("))

    def test_publish_reloads_what_the_gate_lets_through(self):
        publish = body_of(APP_MODEL, "private func publishComplications()")
        self.assertIn(
            "for kind in decision.reload { WidgetCenter.shared.reloadTimelines(ofKind: kind.widgetKind) }", publish)
        # Every kind let through (no earlier file, another account, other entry dates): one reload of all.
        self.assertIn("if decision.reload.count == WatchWidgetKind.allCases.count {", publish)
        # The signed-out deletion and the all-kinds case are the only full reloads here.
        self.assertEqual(publish.count("reloadAllTimelines()"), 2)
        self.assertNotIn("for kind in kinds", publish)

    def test_kind_strings_have_one_source(self):
        self.assertIn('public var widgetKind: String { "in.beyondrep.watch.\\(rawValue)" }', self.CONTENT)
        self.assertIn("StaticConfiguration(kind: kind.widgetKind, provider: provider)", self.WIDGETS)
        self.assertNotIn('"in.beyondrep.watch.', self.WIDGETS)

    def test_provider_shares_the_low_band_rule(self):
        self.assertIn("lowBand: WatchWidgetContent.isLowBand(kind, content: content, snapshot: snapshot)",
                      self.PROVIDER)
        self.assertNotIn('energyBand == "low"', self.PROVIDER)


class WatchComplicationReloadGateTest(unittest.TestCase):
    """The gate runs on every publish, so a kind left pending by a skipped background reload is
    caught up by the next wake (the 15 minute refresh) even when the file did not change; the
    app's foreground state comes from the scene phase; the gate's state is saved next to the
    snapshot and reset whenever every timeline reloaded."""

    APP = (SOURCES / "App" / "BeyondRepWatchApp.swift").read_text(encoding="utf-8")
    PUBLISH = body_of(APP_MODEL, "private func publishComplications()")

    def test_the_gate_runs_on_every_publish(self):
        # No early return when the file did not change: a pending kind must still be caught up.
        self.assertNotIn("guard (try? store.update(snapshot)) == true else { return }", self.PUBLISH)
        self.assertIn("let gateStore = ComplicationReloadGateStore(directory: directory)", self.PUBLISH)
        self.assertIn("let gate = gateStore.read()", self.PUBLISH)
        self.assertIn(
            "let decision = gate.decide(\n"
            "            changed: changed, urgent: urgent, shows: shows, now: now, foreground: isForeground)",
            self.PUBLISH)
        after_update = self.PUBLISH[self.PUBLISH.index("let wrote = (try? store.update(snapshot)) == true"):]
        self.assertIn("gate.decide(", after_update)
        self.assertNotIn("return", after_update.split("gate.decide(", 1)[0])

    def test_the_gate_state_is_saved_after_the_decision(self):
        self.assertIn("if decision.next != gate { try? gateStore.save(decision.next) }", self.PUBLISH)
        self.assertLess(self.PUBLISH.index("gate.decide("), self.PUBLISH.index("gateStore.save(decision.next)"))

    def test_each_reload_records_what_the_face_shows(self):
        # The file on the face after this call: the new snapshot when written; otherwise the
        # earlier file (unchanged, it is the same; a failed write left it there).
        self.assertIn("let onFace: ComplicationSnapshot? = wrote ? snapshot : previous", self.PUBLISH)
        self.assertIn("let shows = ComplicationRefresh.showsValue(snapshot: onFace, now: now, timeZone: .current)",
                      self.PUBLISH)
        self.assertLess(self.PUBLISH.index("let shows = "), self.PUBLISH.index("gate.decide("))

    def test_sign_out_resets_the_gate(self):
        signed_out = self.PUBLISH[: self.PUBLISH.index("let now = Date()")]
        self.assertIn("if (try? store.update(nil)) == true || everyKind {", signed_out)
        self.assertIn("WidgetCenter.shared.reloadAllTimelines()", signed_out)
        self.assertIn("resetReloadGate()", signed_out)
        self.assertEqual(self.PUBLISH.count("resetReloadGate()"), 1, "only signed out empties the gate")
        reset = body_of(APP_MODEL, "private func resetReloadGate()")
        self.assertIn("ComplicationStore.groupDirectory()", reset)
        self.assertIn("ComplicationReloadGateStore(directory: directory).save(ComplicationReloadGate())", reset)

    def test_a_time_zone_change_reloads_every_kind_once_and_stamps_the_gate(self):
        changed = body_of(APP_MODEL, "private func timeZoneDidChange()")
        # No reload of its own: refresh() ends in publishComplications, which reloads every kind
        # once and saves each as reloaded now (an empty gate would let every kind reload again
        # on the next background wake, a second spend for nothing).
        self.assertNotIn("reloadAllTimelines()", changed)
        self.assertNotIn("resetReloadGate()", changed)
        self.assertIn("reloadEveryKindOnPublish = true", changed)
        self.assertLess(changed.index("reloadEveryKindOnPublish = true"), changed.index("refresh()"))
        self.assertIn("private var reloadEveryKindOnPublish = false", APP_MODEL)
        # Read and cleared first, before any return, so it never outlives this call.
        head = self.PUBLISH[: self.PUBLISH.index("guard let directory = ComplicationStore.groupDirectory()")]
        self.assertIn("let everyKind = reloadEveryKindOnPublish\n        reloadEveryKindOnPublish = false", head)
        self.assertIn(
            "if everyKind {\n"
            "            changed = WatchWidgetKind.allCases\n"
            "            urgent = WatchWidgetKind.allCases\n"
            "        }",
            self.PUBLISH)
        self.assertLess(self.PUBLISH.index("if everyKind {"), self.PUBLISH.index("gate.decide("))
        self.assertEqual(APP_MODEL.count("reloadEveryKindOnPublish = true"), 1)

    def test_the_foreground_flag_follows_the_scene_phase(self):
        self.assertIn("var isForeground = false", APP_MODEL)
        # initial: true (watchOS 10): a cold launch straight into .active also runs the handler.
        handler = body_of(self.APP, ".onChange(of: scenePhase, initial: true) { oldPhase, phase in")
        self.assertIn("model.isForeground = phase == .active", handler)
        flag = handler.index("model.isForeground = phase == .active")
        self.assertLess(flag, handler.index("model.refresh()"))
        self.assertLess(flag, handler.index("model.stopPeriodicHealthRefresh()"))
        # The launch call (old and new phase equal) in .inactive or .background schedules nothing:
        # applicationDidFinishLaunching already scheduled the refresh.
        leaving = handler[handler.index("} else if phase != oldPhase {"):]
        self.assertIn("model.stopPeriodicHealthRefresh()", leaving)
        self.assertIn("if phase == .background { WatchAppDelegate.scheduleRefresh() }", leaving)
        self.assertEqual(handler.count("scheduleRefresh()"), 1)
        self.assertNotIn(".onChange(of: scenePhase) {", self.APP)

    def test_the_interval_is_documented_as_forty_minutes(self):
        adr = (ROOT / "docs" / "adr" / "0012-apple-watch-companion.md").read_text(encoding="utf-8")
        release = (ROOT / "docs" / "RELEASE.md").read_text(encoding="utf-8")
        amendment = adr[adr.index("**Amendment, 2026-12-12, complication reloads:**"):].split("\n", 1)[0]
        self.assertIn("at most once every 40 minutes per kind (36 a day)", amendment)
        self.assertNotIn("30 minutes", amendment)
        follow_up = release[release.index("Follow-up (2026-12-12)"):].split("\n", 1)[0]
        self.assertIn("at most one per kind every 40 minutes", follow_up)
        self.assertNotIn("every 30 minutes", follow_up)
        self.assertIn("at most every 40 minutes", body_of_comment(APP_MODEL, "private func publishComplications()"))

    def test_the_gate_file_is_never_logged(self):
        store = (SOURCES.parent / "Packages" / "BeyondRepWatchCore" / "Sources" / "BeyondRepWatchCore"
                 / "Complication" / "ComplicationStore.swift").read_text(encoding="utf-8")
        self.assertIn("public struct ComplicationReloadGateStore", store)
        self.assertIn('appendingPathComponent("reload-gate.json", isDirectory: false)', store)
        self.assertIn("ComplicationStore.writeOptions", body_of(store, "public func save(_ gate: ComplicationReloadGate)"))
        for token in ("print(", "NSLog", "os_log", "Logger("):
            self.assertNotIn(token, store)


class WatchComplicationWriterTest(unittest.TestCase):
    def test_publish_runs_at_the_end_of_refresh_and_in_did_act(self):
        refresh = body_of(APP_MODEL, "func refresh()")
        self.assertTrue(refresh.rstrip().removesuffix("}").rstrip().endswith("publishComplications()"))
        self.assertIn("publishComplications()", body_of(APP_MODEL, "private func didAct()"))

    def test_writer_uses_the_protected_store_and_reloads_timelines(self):
        self.assertIn("import WidgetKit", APP_MODEL)
        self.assertIn("ComplicationStore(", APP_MODEL)
        self.assertIn("WidgetCenter.shared.reloadAllTimelines()", APP_MODEL)
        publish = body_of(APP_MODEL, "private func publishComplications()")
        self.assertIn("ComplicationStore.groupDirectory()", publish)
        self.assertIn("guard journal != nil", publish)
        self.assertIn("try? store.update(", publish)

    def test_signed_out_deletes_the_file(self):
        publish = body_of(APP_MODEL, "private func publishComplications()")
        self.assertIn("update(nil)", publish)
        self.assertRegex(publish, r"guard journal != nil, let account = boundAccount else")

    def test_journal_that_failed_to_open_deletes_the_file(self):
        # An earlier run's health values never stay on the face when the journal cannot open.
        refresh = body_of(APP_MODEL, "func refresh()")
        self.assertIn("guard let journal else {\n            publishComplications()\n            return\n        }", refresh)
        publish = body_of(APP_MODEL, "private func publishComplications()")
        self.assertNotIn("guard journal != nil, let directory", publish)

    def test_time_zone_change_reloads_timelines(self):
        # Timeline entries are built in the zone of the time they were made.
        self.assertIn(".NSSystemTimeZoneDidChange", APP_MODEL)
        changed = body_of(APP_MODEL, "private func timeZoneDidChange()")
        self.assertIn("scheduleMidnightRefresh()", changed)
        self.assertIn("refresh()", changed)
        # The full reload happens once, in the publish at the end of refresh() (the gate test
        # WatchComplicationReloadGateTest pins the flag that asks for it).
        self.assertIn("reloadEveryKindOnPublish = true", changed)
        self.assertIn("observeTimeZone()", body_of(APP_MODEL, "init(journalURL: URL? = nil)"))

    def test_held_comment_names_the_complication_file(self):
        held = APP_MODEL.split("private var held: HeldWatchHealth?")[0].rsplit("\n\n", 1)[1]
        self.assertNotIn("Memory only", held)
        self.assertIn("complication", held)
        self.assertIn("only on-disk copy", held)

    def test_no_logging_in_the_app_model(self):
        for token in ("print(", "NSLog", "os_log", "Logger("):
            self.assertNotIn(token, APP_MODEL)

    def test_root_view_opens_links_and_routes_recovery(self):
        self.assertIn(".onOpenURL", ROOT_VIEW)
        self.assertIn("WatchLink(url: url)", ROOT_VIEW)
        self.assertIn("case .recovery", ROOT_VIEW)
        self.assertIn("NavigationStack(path: $path)", ROOT_VIEW)
        for link in ("home", "train", "workout", "today", "energy", "sleep", "heart", "hrv", "steps", "recovery"):
            self.assertRegex(ROOT_VIEW, rf"case \.{link}\b")

    def test_recovery_view(self):
        text = RECOVERY.read_text(encoding="utf-8")
        self.assertIn('"Estimated recovery"', text)
        self.assertIn('"Muscle recovery"', text)
        self.assertIn("NoDataView()", text)
        self.assertIsNone(re.search(r"plan|readiness|rest day", text, re.I))

    def test_entitlements_carry_the_app_group(self):
        text = (ROOT / "apps" / "watch_os" / "BeyondRepWatch.entitlements").read_text(encoding="utf-8")
        self.assertIn("group.in.beyondrep.app", text)


if __name__ == "__main__":
    unittest.main()
