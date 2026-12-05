"""The iPhone and iPad widget extension is embedded in Runner by a committed script (#83 PR 3).

Checks the generated project file, the extension's Info.plist and entitlements, that the
extension compiles BeyondRepWidgetCore by reference, that health values are marked privacy
sensitive, the wording guards, the CI assertions, and (when Ruby and the pinned xcodeproj gem are
available) that re-running the widget and the watch scripts changes nothing.
"""

import os
import plistlib
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / "apps" / "mobile" / "ios"
PBXPROJ = IOS / "Runner.xcodeproj" / "project.pbxproj"
SCRIPT = ROOT / "tool" / "embed_widget_target.rb"
WATCH_SCRIPT = ROOT / "tool" / "embed_watch_target.rb"
EXT = IOS / "BeyondRepWidgets"
CORE = IOS / "Packages" / "BeyondRepWidgetCore" / "Sources" / "BeyondRepWidgetCore"
WORKFLOW = ROOT / ".github" / "workflows" / "watchos_smoke.yml"
APP_GROUP = "group.in.beyondrep.app"

# Widget files that show a health or energy value: each marks it privacy sensitive.
HEALTH_VIEWS = (
    "TodayWidget.swift",
    "EnergyWidget.swift",
    "SleepWidget.swift",
    "HealthOverviewWidget.swift",
    "ActivityWidget.swift",
    "HeartWidget.swift",
    "BodyWidget.swift",
    "MetricWidget.swift",
    "StepsWidget.swift",
    "RestingHRWidget.swift",
    "HRVWidget.swift",
)
# Training-only widgets: titles, counts and week stay visible on a locked device.
TRAINING_VIEWS = (
    "NextWorkoutWidget.swift",
    "TrainWidget.swift",
    "WeeklyWidget.swift",
    "RecoveryWidget.swift",
    "VolumeWidget.swift",
    "StreakWidget.swift",
)
SENSITIVE = re.compile(r"\.privacySensitive\(\)|sensitive: (true|[\w.]*isHealth)\b")
FORBIDDEN = (
    re.compile(r"\bplan(ned|s)?\b", re.IGNORECASE),
    re.compile(r"readiness", re.IGNORECASE),
    re.compile(r"rest day", re.IGNORECASE),
    re.compile(r"\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday)s?\b", re.IGNORECASE),
)


def configs(pbx):
    return re.findall(r"isa = XCBuildConfiguration;.*?buildSettings = \{(.*?)\n\t\t\t\};", pbx, re.S)


def widget_configs(pbx):
    return [c for c in configs(pbx) if "PRODUCT_BUNDLE_IDENTIFIER = in.beyondrep.app.widgets;" in c]


def runner_phases(pbx):
    block = pbx.split("/* Runner */ = {\n\t\t\tisa = PBXNativeTarget;", 1)[1].split("productType", 1)[0]
    phases = block.split("buildPhases = (", 1)[1].split(");", 1)[0]
    deps = block.split("dependencies = (", 1)[1].split(");", 1)[0]
    return re.findall(r"/\* (.+?) \*/", phases), deps


def swift_strings(text):
    """String literals in Swift source, without comments."""
    code = "\n".join(line.split("//", 1)[0] for line in text.splitlines())
    return re.findall(r'"((?:[^"\\]|\\.)*)"', code)


class WidgetEmbeddingTest(unittest.TestCase):
    def setUp(self):
        self.pbx = PBXPROJ.read_text(encoding="utf-8")

    def test_extension_target_and_bundle_id(self):
        self.assertIn("name = BeyondRepWidgets;", self.pbx)
        self.assertIn('productType = "com.apple.product-type.app-extension";', self.pbx)
        self.assertIn("BeyondRepWidgets.appex", self.pbx)
        widget = widget_configs(self.pbx)
        self.assertEqual(len(widget), 3, "Debug, Release and Profile")
        for config in widget:
            self.assertIn("IPHONEOS_DEPLOYMENT_TARGET = 17.0;", config)
            self.assertIn('TARGETED_DEVICE_FAMILY = "1,2";', config)
            self.assertIn("APPLICATION_EXTENSION_API_ONLY = YES;", config)
            self.assertIn("SWIFT_VERSION = 5.0;", config)
            self.assertIn("SKIP_INSTALL = YES;", config)
            self.assertIn("CODE_SIGN_ENTITLEMENTS = BeyondRepWidgets/BeyondRepWidgets.entitlements;", config)
            self.assertIn("INFOPLIST_FILE = BeyondRepWidgets/Info.plist;", config)
            self.assertIn('MARKETING_VERSION = "$(FLUTTER_BUILD_NAME)";', config)
            self.assertIn('CURRENT_PROJECT_VERSION = "$(FLUTTER_BUILD_NUMBER)";', config)
            self.assertIn("SDKROOT = iphoneos;", config)
            # The display name comes from BeyondRepWidgets/Info.plist only.
            self.assertNotIn("INFOPLIST_KEY_CFBundleDisplayName", config)
            self.assertIn("Widgets.xcconfig", self.pbx)

    def test_runner_stays_on_ios_15(self):
        runner = [c for c in configs(self.pbx) if "PRODUCT_BUNDLE_IDENTIFIER = in.beyondrep.app;" in c]
        self.assertEqual(len(runner), 3)
        for config in runner:
            self.assertNotIn("IPHONEOS_DEPLOYMENT_TARGET = 17.0;", config)
        project = [c for c in configs(self.pbx) if "PRODUCT_BUNDLE_IDENTIFIER" not in c and "SDKROOT = iphoneos;" in c]
        self.assertTrue(project)
        for config in project:
            self.assertIn("IPHONEOS_DEPLOYMENT_TARGET = 15.0;", config)

    def test_widgets_xcconfig_includes_only_flutter_generated_settings(self):
        text = (IOS / "Flutter" / "Widgets.xcconfig").read_text(encoding="utf-8")
        self.assertEqual(text, '#include "Generated.xcconfig"\n')

    def test_info_plist_declares_the_widgetkit_extension_point(self):
        info = plistlib.loads((EXT / "Info.plist").read_bytes())
        self.assertEqual(info["NSExtension"], {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"})
        self.assertEqual(info["CFBundleDisplayName"], "BeyondRep")
        self.assertEqual(info["CFBundleShortVersionString"], "$(MARKETING_VERSION)")
        self.assertEqual(info["CFBundleVersion"], "$(CURRENT_PROJECT_VERSION)")
        # A plist in Resources would make two commands produce Info.plist.
        self.assertNotIn("/* Info.plist in Resources", self.pbx)

    def test_app_group_in_both_entitlements(self):
        ext = plistlib.loads((EXT / "BeyondRepWidgets.entitlements").read_bytes())
        self.assertEqual(ext, {"com.apple.security.application-groups": [APP_GROUP]})
        runner = plistlib.loads((IOS / "Runner" / "Runner.entitlements").read_bytes())
        self.assertIn(APP_GROUP, runner["com.apple.security.application-groups"])
        provider = (EXT / "SnapshotProvider.swift").read_text(encoding="utf-8")
        self.assertIn(f'"{APP_GROUP}"', provider)
        self.assertIn('"widgets/snapshot.json"', provider)

    def test_runner_embeds_the_extension_before_thin_binary(self):
        self.assertIn('name = "Embed Foundation Extensions";', self.pbx)
        # The watch app has its own "Embed Foundation Extensions" phase (#83 PR 4): take Runner's by ID.
        block = self.pbx.split("/* Runner */ = {\n\t\t\tisa = PBXNativeTarget;", 1)[1].split("productType", 1)[0]
        (phase_id,) = re.findall(r"(\w+) /\* Embed Foundation Extensions \*/", block)
        phase = self.pbx.split(f"{phase_id} /* Embed Foundation Extensions */ = {{", 1)[1].split("};", 1)[0]
        self.assertIn("dstSubfolderSpec = 13;", phase)
        self.assertIn("BeyondRepWidgets.appex in Embed Foundation Extensions", phase)
        self.assertRegex(
            self.pbx,
            r"BeyondRepWidgets\.appex in Embed Foundation Extensions \*/ = \{isa = PBXBuildFile; "
            r"fileRef = \w+ /\* BeyondRepWidgets\.appex \*/; settings = \{ATTRIBUTES = \(RemoveHeadersOnCopy, \); \}; \};",
        )
        phases, deps = runner_phases(self.pbx)
        self.assertEqual(phases.count("Embed Foundation Extensions"), 1)
        # Flutter's Thin Binary rewrites the bundle: an embed phase after it forms a build cycle.
        self.assertLess(phases.index("Embed Frameworks"), phases.index("Embed Foundation Extensions"))
        self.assertLess(phases.index("Embed Foundation Extensions"), phases.index("Thin Binary"))
        self.assertEqual(deps.count("PBXTargetDependency"), 2, "watch and widgets")

    def test_no_signing_material_in_the_project(self):
        self.assertNotIn("DEVELOPMENT_TEAM", self.pbx)
        self.assertNotIn("PROVISIONING_PROFILE", self.pbx)
        self.assertNotIn("CODE_SIGN_IDENTITY = \"iPhone Distribution", self.pbx)

    def test_every_extension_and_core_swift_file_is_referenced(self):
        on_disk = {f"BeyondRepWidgets/{p.name}" for p in EXT.glob("*.swift")}
        on_disk |= {str(p.relative_to(IOS)) for p in CORE.glob("*.swift")}
        self.assertTrue(any(p.startswith("BeyondRepWidgets/") for p in on_disk))
        referenced = set(re.findall(r'path = "?((?:BeyondRepWidgets|Packages/BeyondRepWidgetCore)/[^;"]+\.swift)"?;', self.pbx))
        self.assertEqual(referenced, on_disk, "run tool/embed_widget_target.rb to sync the Runner project")
        for path in on_disk:
            self.assertIn(f"{Path(path).name} in Sources", self.pbx)

    def test_extension_compiles_the_core_by_reference(self):
        self.assertNotIn("XCRemoteSwiftPackageReference", self.pbx)
        self.assertNotIn("BeyondRepWidgetCore */ = {isa = XCSwiftPackageProductDependency", self.pbx)
        for path in EXT.glob("*.swift"):
            self.assertNotRegex(
                path.read_text(encoding="utf-8"), r"(?m)^import BeyondRepWidgetCore",
                f"{path.name}: the core is compiled into the extension module",
            )

    def test_bundle_has_all_seventeen_widget_kinds(self):
        widgets = set()
        for path in EXT.glob("*Widget.swift"):
            widgets |= set(re.findall(r"struct (\w+Widget): Widget\b", path.read_text(encoding="utf-8")))
        self.assertEqual(len(widgets), 17, sorted(widgets))
        bundle = (EXT / "BeyondRepWidgetsBundle.swift").read_text(encoding="utf-8")
        self.assertIn("@main", bundle)
        for name in widgets:
            self.assertIn(f"{name}()", bundle)
        # A WidgetBundleBuilder block takes at most 10 children.
        for block in re.findall(r"var body: some Widget \{(.*?)\n    \}", bundle, re.S):
            self.assertLessEqual(len(re.findall(r"\w+\(\)", block)), 10)

    def test_metric_widget_is_app_intent_configured_with_ten_metrics(self):
        intent = (EXT / "MetricIntent.swift").read_text(encoding="utf-8")
        self.assertIn("WidgetConfigurationIntent", intent)
        self.assertIn("AppEnum", intent)
        self.assertIn("default: .energy", intent)
        keys = re.findall(r'^\s*case \w+ = "(\w+)"', intent, re.M)
        self.assertEqual(
            keys,
            ["energy", "sleep", "steps", "active_kcal", "resting_hr", "hrv", "weight", "volume", "streak", "workouts_week"],
        )
        metric = (EXT / "MetricWidget.swift").read_text(encoding="utf-8")
        self.assertIn("AppIntentConfiguration(", metric)

    def test_timelines_poll_only_while_there_is_no_snapshot(self):
        for name in ("SnapshotProvider.swift", "MetricIntent.swift"):
            text = (EXT / name).read_text(encoding="utf-8")
            self.assertIn("RefreshTime.entryDates(", text)
            self.assertIn("policy: .never", text)
            self.assertNotIn(".atEnd", text)
            self.assertEqual(text.count(".after("), 1, name)
            self.assertIn("snapshot == nil", text, name)
            self.assertIn(".after(Date().addingTimeInterval(15 * 60))", text, name)

    def test_health_values_are_privacy_sensitive_and_training_values_are_not(self):
        components = (EXT / "Components.swift").read_text(encoding="utf-8")
        self.assertIn(".privacySensitive(sensitive)", components)
        for name in HEALTH_VIEWS:
            text = (EXT / name).read_text(encoding="utf-8")
            self.assertRegex(text, SENSITIVE, f"{name} shows a health value without .privacySensitive()")
        for name in TRAINING_VIEWS:
            text = (EXT / name).read_text(encoding="utf-8")
            self.assertNotRegex(text, SENSITIVE, f"{name} shows training values, which stay visible")
        self.assertEqual(
            {p.name for p in EXT.glob("*Widget.swift")}, set(HEALTH_VIEWS) | set(TRAINING_VIEWS),
            "classify every widget view as health or training",
        )

    def test_redaction_also_hides_health_colours_and_shapes(self):
        # Redaction replaces text but keeps colour and shapes: the amber Low band tag, the energy
        # gauge arc and the sleep stage bar lengths must read redactionReasons and go neutral.
        def view(name, struct):
            text = (EXT / name).read_text(encoding="utf-8")
            return text.split(f"struct {struct}: View", 1)[1].split("\nstruct ", 1)[0]

        tag = view("Components.swift", "TagText")
        self.assertIn("@Environment(\\.redactionReasons)", tag)
        self.assertIn("sensitive && redaction.contains(.privacy) ? WidgetColors.inkSecondary", tag)
        gauge = view("EnergyWidget.swift", "EnergyGauge")
        self.assertIn("@Environment(\\.redactionReasons)", gauge)
        self.assertIn("if !redaction.contains(.privacy), let score", gauge)
        stages = view("SleepWidget.swift", "SleepStages")
        self.assertIn("@Environment(\\.redactionReasons)", stages)
        self.assertIn("redaction.contains(.privacy) ? 0", stages)

    def test_views_use_container_background_and_tap_links(self):
        components = (EXT / "Components.swift").read_text(encoding="utf-8")
        self.assertIn(".containerBackground(", components)
        self.assertIn(".widgetURL(", components)
        self.assertIn(".widgetAccentable()", components)
        self.assertIn("accessibilityElement(children: .combine)", components)
        self.assertIn("dynamicTypeSize", components)
        self.assertIn("Link(destination:", components)
        # Today's session part has its own tap target (Resume or the next workout).
        self.assertIn("LinkArea(link: today.session.link)", (EXT / "TodayWidget.swift").read_text(encoding="utf-8"))
        theme = (EXT / "Theme.swift").read_text(encoding="utf-8")
        self.assertIn("userInterfaceStyle == .dark", theme)
        for hexes in ("171E24", "FFFFFF", "D6FF60", "3D7A12", "4EE6B0", "0A7A58", "FFD18B", "896123"):
            self.assertIn(hexes, theme)

    def test_extension_strings_avoid_forbidden_wording(self):
        for path in EXT.glob("*.swift"):
            for literal in swift_strings(path.read_text(encoding="utf-8")):
                for pattern in FORBIDDEN:
                    self.assertIsNone(pattern.search(literal), f"{path.name}: {literal!r}")

    def test_ci_asserts_the_extension_is_embedded(self):
        text = WORKFLOW.read_text(encoding="utf-8")
        job = text.split("  ios-with-watch:", 1)[1]
        self.assertIn("PlugIns/BeyondRepWidgets.appex", job)
        self.assertIn('"in.beyondrep.app.widgets"', job)
        self.assertIn("com.apple.widgetkit-extension", job)
        self.assertIn('phone["CFBundleShortVersionString"]', job.split("PlugIns/BeyondRepWidgets.appex", 1)[1])

    def _bundle_ready(self):
        ruby, bundle = shutil.which("ruby"), shutil.which("bundle")
        if not ruby or not bundle:
            self.skipTest("ruby/bundler not installed")
        probe = subprocess.run(
            [bundle, "exec", ruby, "-e", 'require "xcodeproj"'],
            cwd=ROOT / "tool", capture_output=True, text=True,
        )
        if probe.returncode != 0:
            self.skipTest("the pinned xcodeproj gem is not installed (cd tool && bundle install)")
        return ruby, bundle

    def test_widget_and_watch_scripts_are_idempotent_together(self):
        ruby, bundle = self._bundle_ready()
        with tempfile.TemporaryDirectory() as tmp:
            # The scripts write Flutter/*.xcconfig next to the project, so copy the ios folder layout.
            ios = Path(tmp) / "ios"
            (ios / "Flutter").mkdir(parents=True)
            for name in ("Watch.xcconfig", "Widgets.xcconfig"):
                shutil.copy(IOS / "Flutter" / name, ios / "Flutter" / name)
            copy = ios / "Runner.xcodeproj"
            shutil.copytree(IOS / "Runner.xcodeproj", copy)
            before = (copy / "project.pbxproj").read_bytes()
            env = dict(os.environ, BEYONDREP_WIDGETS_IOS_DIR=str(IOS))
            for script in (SCRIPT, WATCH_SCRIPT, SCRIPT):
                run = subprocess.run(
                    [bundle, "exec", ruby, str(script), str(copy)],
                    cwd=ROOT / "tool", capture_output=True, text=True, env=env,
                )
                self.assertEqual(run.returncode, 0, run.stderr)
                self.assertEqual((copy / "project.pbxproj").read_bytes(), before, f"{script.name} changed the project")
        self.assertEqual(PBXPROJ.read_text(encoding="utf-8"), self.pbx)


if __name__ == "__main__":
    unittest.main()
