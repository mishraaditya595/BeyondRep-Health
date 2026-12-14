"""Wear OS unit tests run Robolectric offline: every Android SDK the tests run on has its
`android-all-instrumented` jar resolved by Gradle (and cached by CI), and no test downloads a jar
from Maven at run time. Run from the repository root.
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "apps" / "wear_os" / "app"
BUILD = APP / "build.gradle.kts"
TESTS = APP / "src" / "test"

# The jar each Robolectric release reads per SDK (DefaultSdkProvider and its "-i<n>" suffix).
# When Robolectric is upgraded, add its row from that release's DefaultSdkProvider.
ANDROID_ALL = {
    "4.14.1": {
        34: "14-robolectric-10818077-i7",
        35: "15-robolectric-12650502-i7",
    },
}


def robolectric_version(text: str) -> str:
    match = re.search(r'"org\.robolectric:robolectric:([^"]+)"', text)
    assert match, "no org.robolectric:robolectric dependency"
    return match.group(1)


def sdks_in_use(build: str) -> set[int]:
    target = re.search(r"targetSdk\s*=\s*(\d+)", build)
    assert target, "no targetSdk"
    sdks = {int(target.group(1))}
    for source in TESTS.rglob("*.kt"):
        for group in re.findall(r"sdk\s*=\s*\[([^\]]*)\]", source.read_text(encoding="utf-8")):
            sdks.update(int(n) for n in re.findall(r"\d+", group))
    return sdks


class WearRobolectricOfflineTest(unittest.TestCase):
    def setUp(self):
        self.build = BUILD.read_text(encoding="utf-8")

    def test_every_sdk_in_use_has_its_jar(self):
        version = robolectric_version(self.build)
        self.assertIn(version, ANDROID_ALL, f"add the android-all-instrumented jars of Robolectric {version}")
        declared = set(re.findall(
            r'robolectricAndroidJars\("org\.robolectric:android-all-instrumented:([^"]+)"\)', self.build))
        for sdk in sorted(sdks_in_use(self.build)):
            self.assertIn(sdk, ANDROID_ALL[version], f"Robolectric {version} has no SDK {sdk} jar in this table")
            self.assertIn(ANDROID_ALL[version][sdk], declared, f"SDK {sdk} jar not declared")

    def test_tests_run_offline_from_the_synced_jars(self):
        self.assertRegex(self.build, r'systemProperty\("robolectric\.offline",\s*"true"\)')
        self.assertRegex(self.build, r'systemProperty\("robolectric\.dependency\.dir",')
        self.assertRegex(self.build, r"dependsOn\(syncRobolectricAndroidJars\)")
        self.assertRegex(self.build, r"from\(robolectricAndroidJars\)")

    def test_the_jar_configuration_is_not_transitive(self):
        # The jars are whole Android platforms; their POM dependencies are not needed.
        self.assertRegex(self.build, r"robolectricAndroidJars[^\n]*by configurations\.creating\s*\{[^}]*isTransitive\s*=\s*false")


if __name__ == "__main__":
    unittest.main()
