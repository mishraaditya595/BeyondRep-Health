"""The Apple Watch widget extension (complications and Smart Stack, #83 PR 4).

Checks both project generators (XcodeGen project.yml for the standalone watch build, and
tool/embed_watch_target.rb for the Runner project), the extension's Info.plist and entitlements,
that the extension sources are not compiled into the watch app, that health values are privacy
sensitive, the CI assertion, and (when Ruby and the pinned xcodeproj gem are available) that
re-running the script changes nothing and syncs added and removed widget files.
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
SCRIPT = ROOT / "tool" / "embed_watch_target.rb"
WATCH = ROOT / "apps" / "watch_os"
WIDGETS = WATCH / "Sources" / "Widgets"
WORKFLOW = ROOT / ".github" / "workflows" / "watchos_smoke.yml"
APP_GROUP = "group.in.beyondrep.app"
BUNDLE_ID = "in.beyondrep.app.watchkitapp.widgets"
KINDS = (
    "energy", "next_workout", "train", "weekly", "sleep",
    "resting_hr", "hrv", "steps", "active_kcal", "recovery",
)
HEALTH_KINDS = ("energy", "sleep", "resting_hr", "hrv", "steps", "active_kcal")
FORBIDDEN = (
    re.compile(r"\bplan(ned|s)?\b", re.IGNORECASE),
    re.compile(r"readiness", re.IGNORECASE),
    re.compile(r"rest day", re.IGNORECASE),
    re.compile(r"\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday)s?\b", re.IGNORECASE),
)


def configs(pbx):
    return re.findall(r"isa = XCBuildConfiguration;.*?buildSettings = \{(.*?)\n\t\t\t\};", pbx, re.S)


def native_target(pbx, name):
    """The PBXNativeTarget block of `name`."""
    match = re.search(
        r"\t\t(\w+) /\* " + re.escape(name) + r" \*/ = \{\n\t\t\tisa = PBXNativeTarget;(.*?)\n\t\t\};",
        pbx, re.S,
    )
    assert match, f"target {name} not found"
    return match.group(2)


def phase_ids(target_block, kind):
    """IDs of the build phases of a target whose comment is `kind` (e.g. Sources)."""
    phases = target_block.split("buildPhases = (", 1)[1].split(");", 1)[0]
    return re.findall(r"(\w+) /\* " + re.escape(kind) + r" \*/", phases)


def phase_block(pbx, phase_id):
    match = re.search(r"\t\t" + phase_id + r" /\* [^*]+ \*/ = \{(.*?)\n\t\t\};", pbx, re.S)
    assert match, f"phase {phase_id} not found"
    return match.group(1)


def swift_strings(text):
    code = "\n".join(line.split("//", 1)[0] for line in text.splitlines())
    return re.findall(r'"((?:[^"\\]|\\.)*)"', code)


class WatchWidgetEmbeddingTest(unittest.TestCase):
    def setUp(self):
        self.pbx = PBXPROJ.read_text(encoding="utf-8")
        self.yml = (WATCH / "project.yml").read_text(encoding="utf-8")

    def test_runner_project_has_the_extension_target(self):
        self.assertIn("BeyondRepWatchWidgets.appex", self.pbx)
        block = native_target(self.pbx, "BeyondRepWatchWidgets")
        self.assertIn('productType = "com.apple.product-type.app-extension";', block)
        ext = [c for c in configs(self.pbx) if f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};" in c]
        self.assertEqual(len(ext), 3, "Debug, Release and Profile")
        for config in ext:
            self.assertIn("WATCHOS_DEPLOYMENT_TARGET = 10.0;", config)
            self.assertIn("SDKROOT = watchos;", config)
            self.assertIn('SUPPORTED_PLATFORMS = "watchos watchsimulator";', config)
            self.assertIn("APPLICATION_EXTENSION_API_ONLY = YES;", config)
            self.assertIn("SKIP_INSTALL = YES;", config)
            self.assertIn("TARGETED_DEVICE_FAMILY = 4;", config)
            self.assertIn("CODE_SIGN_STYLE = Automatic;", config)
            self.assertIn("CODE_SIGN_ENTITLEMENTS = ../../watch_os/BeyondRepWatchWidgets.entitlements;", config)
            self.assertIn("INFOPLIST_FILE = ../../watch_os/Sources/Widgets/Info.plist;", config)
            self.assertIn("GENERATE_INFOPLIST_FILE = YES;", config)
            self.assertIn('MARKETING_VERSION = "$(FLUTTER_BUILD_NAME)";', config)
            self.assertIn('CURRENT_PROJECT_VERSION = "$(FLUTTER_BUILD_NUMBER)";', config)
            self.assertIn("@executable_path/../../Frameworks", config)
        # Version numbers come from Flutter's Generated.xcconfig, without the CocoaPods settings.
        ext_configs = re.findall(
            r"isa = XCBuildConfiguration;\n\t\t\tbaseConfigurationReference = \w+ /\* (\S+) \*/;"
            r"\n\t\t\tbuildSettings = \{[^}]*?PRODUCT_BUNDLE_IDENTIFIER = " + re.escape(BUNDLE_ID) + ";",
            self.pbx, re.S,
        )
        self.assertEqual(ext_configs, ["Watch.xcconfig"] * 3)

    def test_watch_app_embeds_the_extension_in_plugins(self):
        watch = native_target(self.pbx, "BeyondRepWatch")
        ids = phase_ids(watch, "Embed Foundation Extensions")
        self.assertEqual(len(ids), 1, "the watch target owns one Embed Foundation Extensions phase")
        phase = phase_block(self.pbx, ids[0])
        self.assertIn("isa = PBXCopyFilesBuildPhase;", phase)
        self.assertIn("dstSubfolderSpec = 13;", phase)
        self.assertIn("BeyondRepWatchWidgets.appex in Embed Foundation Extensions", phase)
        self.assertNotIn("BeyondRepWidgets.appex", phase)
        self.assertIn("PBXTargetDependency", watch.split("dependencies = (", 1)[1].split(");", 1)[0])
        # The phone's Runner embeds only its own widget extension, never the watch one.
        runner = native_target(self.pbx, "Runner")
        for runner_id in phase_ids(runner, "Embed Foundation Extensions"):
            self.assertNotIn("BeyondRepWatchWidgets.appex", phase_block(self.pbx, runner_id))

    def test_extension_sources_are_compiled_only_by_the_extension(self):
        on_disk = sorted(p.name for p in WIDGETS.glob("*.swift"))
        self.assertTrue(on_disk)
        ext_sources = phase_block(self.pbx, phase_ids(native_target(self.pbx, "BeyondRepWatchWidgets"), "Sources")[0])
        watch_sources = phase_block(self.pbx, phase_ids(native_target(self.pbx, "BeyondRepWatch"), "Sources")[0])
        for name in on_disk:
            self.assertIn(f"{name} in Sources", ext_sources)
            self.assertNotIn(f"{name} in Sources", watch_sources)
        # The core is compiled into the extension by reference.
        for name in ("WatchWidgetContent.swift", "ComplicationStore.swift", "ComplicationRefresh.swift"):
            self.assertIn(f"{name} in Sources", ext_sources)
        self.assertIn(
            "libsqlite3.tbd in Frameworks",
            phase_block(self.pbx, phase_ids(native_target(self.pbx, "BeyondRepWatchWidgets"), "Frameworks")[0]),
        )
        referenced = set(re.findall(r'path = "?(Sources/Widgets/[^;"]+\.swift)"?;', self.pbx))
        self.assertEqual(referenced, {f"Sources/Widgets/{n}" for n in on_disk})

    def test_entitlements_hold_the_app_group(self):
        ext = plistlib.loads((WATCH / "BeyondRepWatchWidgets.entitlements").read_bytes())
        self.assertEqual(ext, {"com.apple.security.application-groups": [APP_GROUP]})
        app = plistlib.loads((WATCH / "BeyondRepWatch.entitlements").read_bytes())
        self.assertEqual(app, {
            "com.apple.developer.healthkit": True,
            "com.apple.developer.healthkit.access": [],
            "com.apple.developer.healthkit.background-delivery": True,
            "com.apple.security.application-groups": [APP_GROUP],
        })

    def test_info_plist_declares_the_widgetkit_extension_point(self):
        info = plistlib.loads((WIDGETS / "Info.plist").read_bytes())
        self.assertEqual(info["NSExtension"], {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"})
        self.assertEqual(info["CFBundleDisplayName"], "BeyondRep")
        self.assertEqual(info["CFBundleShortVersionString"], "$(MARKETING_VERSION)")
        self.assertEqual(info["CFBundleVersion"], "$(CURRENT_PROJECT_VERSION)")
        self.assertNotIn("/* Info.plist in Resources", self.pbx)

    def test_xcodegen_spec_builds_and_embeds_the_extension(self):
        targets = self.yml.split("\ntargets:\n", 1)[1]
        app, ext = targets.split("\n  BeyondRepWatchWidgets:\n", 1)
        self.assertIn("- Widgets/**", app.split("sources:", 1)[1].split("dependencies:", 1)[0])
        self.assertIn("- target: BeyondRepWatchWidgets", app)
        self.assertIn("CODE_SIGN_ENTITLEMENTS: BeyondRepWatch.entitlements", app)
        self.assertIn("type: app-extension", ext)
        self.assertIn("platform: watchOS", ext)
        self.assertIn('deploymentTarget: "10.0"', ext)
        self.assertIn("path: Sources/Widgets", ext)
        self.assertIn("- Info.plist", ext)
        self.assertIn("path: Packages/BeyondRepWatchCore/Sources/BeyondRepWatchCore", ext)
        self.assertIn("- sdk: libsqlite3.tbd", ext)
        for line in (
            f"PRODUCT_BUNDLE_IDENTIFIER: {BUNDLE_ID}",
            "INFOPLIST_FILE: Sources/Widgets/Info.plist",
            "GENERATE_INFOPLIST_FILE: YES",
            "CODE_SIGN_ENTITLEMENTS: BeyondRepWatchWidgets.entitlements",
            "APPLICATION_EXTENSION_API_ONLY: YES",
            "SKIP_INSTALL: YES",
        ):
            self.assertIn(line, ext)

    def test_no_signing_material(self):
        for text in (self.pbx, self.yml):
            self.assertNotIn("DEVELOPMENT_TEAM", text)
            self.assertNotIn("PROVISIONING_PROFILE", text)

    def test_bundle_has_the_ten_kinds(self):
        widgets = (WIDGETS / "ComplicationWidgets.swift").read_text(encoding="utf-8")
        structs = re.findall(r"struct (\w+): Widget\b", widgets)
        self.assertEqual(len(structs), 10, structs)
        self.assertEqual(re.findall(r"kind: \.(\w+)", widgets), [
            "energy", "nextWorkout", "train", "weekly", "sleep",
            "restingHr", "hrv", "steps", "activeKcal", "recovery",
        ])
        self.assertIn("StaticConfiguration(kind: kind.widgetKind,", widgets)
        content = (WATCH / "Packages" / "BeyondRepWatchCore" / "Sources" / "BeyondRepWatchCore"
                   / "Complication" / "WatchWidgetContent.swift").read_text(encoding="utf-8")
        self.assertIn('"in.beyondrep.watch.\\(rawValue)"', content)
        bundle = (WIDGETS / "BeyondRepWatchWidgetsBundle.swift").read_text(encoding="utf-8")
        self.assertIn("@main", bundle)
        for name in structs:
            self.assertEqual(bundle.count(f"{name}()"), 1, name)

    def test_families_follow_the_catalogue(self):
        widgets = (WIDGETS / "ComplicationWidgets.swift").read_text(encoding="utf-8")
        found = dict(re.findall(r"kind: \.(\w+),\s*families: \[([^\]]*)\]", widgets))
        c, r, i, k = ".accessoryCircular", ".accessoryRectangular", ".accessoryInline", ".accessoryCorner"
        expected = {
            "energy": [c, r, i, k],
            "nextWorkout": [c, r, i],
            "train": [c, k],
            "weekly": [c, r, i, k],
            "sleep": [c, r, i, k],
            "restingHr": [c, i, k],
            "hrv": [c, i, k],
            "steps": [c, i, k],
            "activeKcal": [c, i, k],
            "recovery": [c, r, i],
        }
        self.assertEqual({key: [f.strip() for f in value.split(",")] for key, value in found.items()}, expected)

    def test_provider_reads_the_group_file_and_polls_only_without_a_file(self):
        provider = (WIDGETS / "ComplicationProvider.swift").read_text(encoding="utf-8")
        self.assertIn("guard let directory = ComplicationStore.groupDirectory()", provider)
        self.assertIn("ComplicationStore(directory: directory).read()", provider)
        self.assertIn("ComplicationRefresh.entryDates(", provider)
        self.assertIn("ComplicationRefresh.relevance(", provider)
        self.assertIn("TimelineEntryRelevance(score:", provider)
        self.assertIn("policy: .never", provider)
        self.assertNotIn(".atEnd", provider)
        # Polls only while there is no readable file (no App Group, before first unlock), as the
        # phone widgets do, so the complications recover without the app rewriting the file.
        self.assertEqual(provider.count(".after("), 1)
        self.assertIn("snapshot == nil", provider)
        self.assertIn(".after(now.addingTimeInterval(15 * 60))", provider)
        self.assertIn("WatchWidgetContent.content(", provider)

    def test_health_values_are_privacy_sensitive_and_redaction_hides_colour_and_gauges(self):
        views = (WIDGETS / "ComplicationViews.swift").read_text(encoding="utf-8")
        self.assertIn(".privacySensitive(", views)
        self.assertIn("WatchWidgetContent.isHealth(", views)
        self.assertIn("@Environment(\\.redactionReasons)", views)
        self.assertIn("redaction.contains(.privacy)", views)
        self.assertIn(".widgetAccentable()", views)
        self.assertIn(".widgetURL(content.link.url)", views)
        self.assertIn(".accessibilityLabel(content.description)", views)
        self.assertIn(".widgetLabel", views)
        self.assertIn(".containerBackground(for: .widget)", views)
        self.assertIn('"figure.strengthtraining.traditional"', views)
        # The one view renders every kind: it is privacy sensitive exactly for the health kinds,
        # and no other file declares a view that could skip that.
        self.assertIn("private var health: Bool { WatchWidgetContent.isHealth(entry.kind) }", views)
        self.assertIn("private var hideHealth: Bool { health && redaction.contains(.privacy) }", views)
        self.assertIn(".privacySensitive(health)", views)
        self.assertEqual(views.count(": View {"), 1)
        for path in WIDGETS.glob("*.swift"):
            if path.name != "ComplicationViews.swift":
                self.assertNotRegex(path.read_text(encoding="utf-8"), r":\s*View\b", path.name)

    def test_voiceover_does_not_speak_hidden_health_values(self):
        # privacySensitive() does not mask a custom accessibility label, and the description holds
        # the value ("Resting 52 bpm"): while health is hidden the combined (redacted) children
        # speak instead, as WidgetChrome.spoken does on the phone (PR 3).
        views = (WIDGETS / "ComplicationViews.swift").read_text(encoding="utf-8")
        self.assertEqual(views.count(".accessibilityLabel("), 1)
        spoken = views.split("@ViewBuilder private func spoken", 1)[1].split("\n    }\n", 1)[0]
        hidden, shown = spoken.split("} else {", 1)
        self.assertIn("if hideHealth {", hidden)
        self.assertIn(".accessibilityElement(children: .combine)", hidden)
        self.assertNotIn("accessibilityLabel", hidden)
        self.assertIn(".accessibilityLabel(content.description)", shown)
        body = views.split("var body: some View {", 1)[1].split("\n    }\n", 1)[0]
        self.assertIn("spoken(", body)
        self.assertNotIn("accessibilityLabel", body)

    def test_extension_strings_avoid_forbidden_wording(self):
        for path in WIDGETS.glob("*.swift"):
            for literal in swift_strings(path.read_text(encoding="utf-8")):
                for pattern in FORBIDDEN:
                    self.assertIsNone(pattern.search(literal), f"{path.name}: {literal!r}")

    def test_extension_does_not_import_the_core_module_unconditionally(self):
        for path in WIDGETS.glob("*.swift"):
            text = path.read_text(encoding="utf-8")
            for match in re.finditer(r"(?m)^import BeyondRepWatchCore", text):
                before = text[: match.start()].rstrip().splitlines()[-1]
                self.assertEqual(before, "#if canImport(BeyondRepWatchCore)", path.name)

    def test_ci_asserts_the_watch_extension_is_embedded(self):
        text = WORKFLOW.read_text(encoding="utf-8")
        job = text.split("  ios-with-watch:", 1)[1]
        self.assertIn("- name: Assert the watch widget extension is embedded", job)
        step = job.split("- name: Assert the watch widget extension is embedded", 1)[1].split("- name:", 1)[0]
        self.assertIn('watch="$app/Watch/BeyondRepWatch.app"', step)
        self.assertIn('appex="$watch/PlugIns/BeyondRepWatchWidgets.appex"', step)
        self.assertIn('test -d "$appex"', step)
        self.assertIn(f'"{BUNDLE_ID}"', step)
        self.assertIn('"com.apple.widgetkit-extension"', step)
        self.assertIn('"watchsimulator"', step)
        self.assertIn('phone["CFBundleShortVersionString"]', step)
        self.assertIn('phone["CFBundleVersion"]', step)
        self.assertLess(job.index("- name: Assert the watch app is embedded"),
                        job.index("- name: Assert the watch widget extension is embedded"))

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

    def test_script_is_idempotent_and_syncs_widget_files(self):
        ruby, bundle = self._bundle_ready()
        with tempfile.TemporaryDirectory() as tmp:
            watch = Path(tmp) / "watch_os"
            shutil.copytree(WATCH, watch)
            copy = Path(tmp) / "Runner.xcodeproj"
            shutil.copytree(IOS / "Runner.xcodeproj", copy)
            before = (copy / "project.pbxproj").read_text(encoding="utf-8")
            env = dict(os.environ, BEYONDREP_WATCH_DIR=str(watch))

            def run():
                result = subprocess.run(
                    [bundle, "exec", ruby, str(SCRIPT), str(copy)],
                    cwd=ROOT / "tool", capture_output=True, text=True, env=env,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                return (copy / "project.pbxproj").read_text(encoding="utf-8")

            self.assertEqual(run(), before, "a run on the committed project changes nothing")

            (watch / "Sources" / "Widgets" / "Extra.swift").write_text("import WidgetKit\n")
            added = run()
            ext = phase_block(added, phase_ids(native_target(added, "BeyondRepWatchWidgets"), "Sources")[0])
            app = phase_block(added, phase_ids(native_target(added, "BeyondRepWatch"), "Sources")[0])
            self.assertIn("Extra.swift in Sources", ext)
            self.assertNotIn("Extra.swift in Sources", app)
            self.assertEqual(run(), added, "a second run changes nothing")

            (watch / "Sources" / "Widgets" / "Extra.swift").unlink()
            self.assertEqual(run(), before)
        self.assertEqual(PBXPROJ.read_text(encoding="utf-8"), self.pbx)


if __name__ == "__main__":
    unittest.main()
