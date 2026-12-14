# Wear OS unit tests: no run-time downloads, no link race

Goal: the `wear_os` job in "Mobile and Wear quality" passes on main again. It has failed on most pushes since 2026-12-10, for two reasons.

## 1. Robolectric downloads its Android jars while the tests run

`:app:testDebugUnitTest` runs on Robolectric 4.14.1. On first use of each SDK it downloads `org.robolectric:android-all-instrumented` from Maven Central into `~/.m2`, which CI does not cache. Each run downloads two large jars (SDK 34 for `@Config(sdk = [34])`, SDK 35 for the rest, from `targetSdk`). When Maven Central refuses (HTTP 429 seen on 2026-12-14), 108 of 127 tests fail in `MavenArtifactFetcher`.

Fix: one Gradle configuration per jar (`robolectricAndroidJar34`, `robolectricAndroidJar35`, from the `robolectricAndroidAll` map) resolves both jars. They are versions of one module, so a single configuration would keep only the newest one; the first CI run of this PR showed exactly that (every SDK 34 test failed in `LocalDependencyResolver`). Then a `Sync` task copies them to `build/robolectric-android-all`, and every `Test` task depends on it and sets `robolectric.offline=true` and `robolectric.dependency.dir`. Gradle downloads them (with its own retries), and `setup-gradle` saves them with the rest of `~/.gradle/caches` from main runs. Pull request runs read that cache but do not save it, so a PR run before the first main run after this merge still downloads them once. The `Test` tasks also take the jars as inputs, so a changed jar reruns the tests.

Check first: `tool/test_wear_robolectric_offline.py` pins that every SDK the tests run on (targetSdk and each `@Config(sdk = [...])`) has its jar declared for the Robolectric version in use, and that the tests run offline. Fails before the change.

## 2. Link tests can open the link while the screens still show "not signed in"

`WatchScreensTest` builds the view model in `setUp`, before the test saves the binding. The view model computes its first state (`Unbound`, nothing saved yet) at once on the journal thread, but its `ui` state updates on the main thread, which Robolectric runs only when a test lets the main looper run. The link tests save data, open the link and call `showRoot()` without letting it run, so the screens can first compose with that stale `Unbound` state. `RootContent` drops a pending link while the sign-in screen shows (intended on a real watch), so the energy link was dropped and `energyLinkOpensTheEnergyDetail` timed out waiting for "Slept 7h 30m". It failed this way on 4 of the 5 main runs since Dec 10 where the Android downloads worked (9eaf3628, 2bec57ee, 66261d18, aea0325b; it passed on 657ed3f2). The recovery and train link tests have the same race.

Fix (test only): the three link tests wait until `ui` is `Ready` (signed in) after saving their data and before opening the link (`awaitReady()`). `Ready` can arrive before the health is in it; that is fine, because the screen the link opens reads `ui` and shows the health when it arrives, within the tests' 5 second waits.

What was checked: the main runs above are the failing evidence. A first try at a test that fails every time (waiting for `Unbound` before saving) passed on CI instead: that wait lets the main looper apply the stale `Unbound` before the data is saved, which is the same cause seen from the other side. It was replaced by the wait for `Ready`.

No app code changes. `:app` compiles and tests only on GitHub CI (no Android SDK in the agent's environment).
