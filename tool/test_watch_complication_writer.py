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
    """Steps change on most background reads: reloading all 10 kinds each time spends watchOS's
    background reload budget and freezes the face later in the day. Only the kinds whose
    content changed reload (ComplicationRefresh.changedKinds, tested in XCTest)."""

    WIDGETS = (SOURCES / "Widgets" / "ComplicationWidgets.swift").read_text(encoding="utf-8")
    PROVIDER = (SOURCES / "Widgets" / "ComplicationProvider.swift").read_text(encoding="utf-8")
    CONTENT = (SOURCES.parent / "Packages" / "BeyondRepWatchCore" / "Sources" / "BeyondRepWatchCore"
               / "Complication" / "WatchWidgetContent.swift").read_text(encoding="utf-8")

    def test_publish_reloads_only_the_kinds_that_changed(self):
        publish = body_of(APP_MODEL, "private func publishComplications()")
        self.assertIn("let previous = store.read()", publish)
        self.assertLess(publish.index("let previous = store.read()"), publish.index("store.update(snapshot)"))
        self.assertIn(
            "ComplicationRefresh.changedKinds(old: previous, new: snapshot, now: now, timeZone: .current)", publish)
        self.assertIn("for kind in kinds { WidgetCenter.shared.reloadTimelines(ofKind: kind.widgetKind) }", publish)
        # Every kind changed (no earlier file, another account, other entry dates): one reload of all.
        self.assertIn("if kinds.count == WatchWidgetKind.allCases.count {", publish)
        # The signed-out deletion and the all-kinds case are the only full reloads here.
        self.assertEqual(publish.count("reloadAllTimelines()"), 2)
        self.assertIn("if (try? store.update(nil)) == true { WidgetCenter.shared.reloadAllTimelines() }", publish)

    def test_kind_strings_have_one_source(self):
        self.assertIn('public var widgetKind: String { "in.beyondrep.watch.\\(rawValue)" }', self.CONTENT)
        self.assertIn("StaticConfiguration(kind: kind.widgetKind, provider: provider)", self.WIDGETS)
        self.assertNotIn('"in.beyondrep.watch.', self.WIDGETS)

    def test_provider_shares_the_low_band_rule(self):
        self.assertIn("lowBand: WatchWidgetContent.isLowBand(kind, content: content, snapshot: snapshot)",
                      self.PROVIDER)
        self.assertNotIn('energyBand == "low"', self.PROVIDER)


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
        self.assertIn("WidgetCenter.shared.reloadAllTimelines()", changed)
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
