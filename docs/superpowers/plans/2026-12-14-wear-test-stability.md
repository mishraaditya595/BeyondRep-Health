# Wear OS unit tests: no run-time downloads, no link race

Goal: the `wear_os` job in "Mobile and Wear quality" passes on main again. It has failed on most pushes since 2026-12-10, for two reasons.

## 1. Robolectric downloads its Android jars while the tests run

`:app:testDebugUnitTest` runs on Robolectric 4.14.1. On first use of each SDK it downloads `org.robolectric:android-all-instrumented` from Maven Central into `~/.m2`, which CI does not cache. Each run downloads two large jars (SDK 34 for `@Config(sdk = [34])`, SDK 35 for the rest, from `targetSdk`). When Maven Central refuses (HTTP 429 seen on 2026-12-14), 108 of 127 tests fail in `MavenArtifactFetcher`.

Fix: one Gradle configuration per jar (`robolectricAndroidJar34`, `robolectricAndroidJar35`, from the `robolectricAndroidAll` map) resolves both jars. They are versions of one module, so a single configuration would keep only the newest one; the first CI run of this PR showed exactly that (every SDK 34 test failed in `LocalDependencyResolver`). Then a `Sync` task copies them to `build/robolectric-android-all`, and every `Test` task depends on it and sets `robolectric.offline=true` and `robolectric.dependency.dir`. Gradle downloads them once (with its own retries) and `setup-gradle` caches them with the rest of `~/.gradle/caches`.

Check first: `tool/test_wear_robolectric_offline.py` pins that every SDK the tests run on (targetSdk and each `@Config(sdk = [...])`) has its jar declared for the Robolectric version in use, and that the tests run offline. Fails before the change.

## 2. Link tests can open the link while the screens still show "not signed in"

`WatchScreensTest` builds the view model in `setUp`, before the test saves the binding. The view model computes its first state at once, so `ui` can still be `Unbound` when `showRoot()` composes. `RootContent` drops a pending link while the sign-in screen shows (intended on a real watch), so the energy link was dropped and `energyLinkOpensTheEnergyDetail` timed out waiting for "Slept 7h 30m". The recovery and train link tests have the same race.

Fix (test only): the three link tests first wait for the `Unbound` state the view model computes before the binding (so the race always happens and the tests pin it), save the data, then wait for `Ready` before opening the link and showing the screens.

Check first: with only the wait for `Unbound` added, `energyLinkOpensTheEnergyDetail` and `linkOpensTheRecoveryScreen` fail on CI every run. With the wait for `Ready`, they pass.

No app code changes. `:app` compiles and tests only on GitHub CI (no Android SDK in the agent's environment).
