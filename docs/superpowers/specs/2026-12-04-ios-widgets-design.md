# Widgets and complications, PR 3: iPhone and iPad widgets (design)

Issue: [#83](https://github.com/mishraaditya595/BeyondRep-Health/issues/83), PR 3 of 4 in the [four-PR plan](https://github.com/mishraaditya595/BeyondRep-Health/issues/83#issuecomment-7403333230). It builds on PR 1 ([#160](https://github.com/mishraaditya595/BeyondRep-Health/pull/160): the contract `contracts/widget_snapshot/v1` and [ADR-0024](../../adr/0024-widget-snapshot-on-device.md)) and mirrors PR 2 ([#161](https://github.com/mishraaditya595/BeyondRep-Health/pull/161), the [Android widgets design](2026-12-04-android-widgets-design.md)). The concept mockups are on branch `design/issue-83-widget-mockups`.

Status: approved by Adi 2026-12-04; implemented in source (PR 3)

## Intent

iPhone and iPad users can add BeyondRep widgets to the home screen. iPhone and iPad users can also add widgets to the Lock Screen. The widgets show the same data, states and tap destinations as Android, drawn with WidgetKit and SwiftUI. Health values are hidden while the device is locked.

## Owner decisions carried over

- The catalogue from the plan, minus Personal Records. There is one configurable Metric widget, and every other widget is fixed.
- There is no rest-day state. The weekly target is the active program's routine length. The wording never says "plan" or "planned".
- The PR count stays at four, with no hardening PR.
- Adi does the Apple setup (App IDs, App Group, profiles and `codemagic.yaml`) once the code is done. The exact steps are at the end of this document.

## Catalogue

### Home screen (iPhone and iPad)

These are the same 13 widgets as Android, with the same content rules (see the Android design's catalogue table):

- Today: medium and large.
- Next workout: small and medium.
- Energy: small.
- Weekly training: medium.
- Muscle recovery: medium.
- Sleep: small and medium.
- Health overview: large.
- Training volume, Training streak, Activity, Heart and Body weight: small.
- Metric: small.

The small widgets also appear in StandBy. iPad uses the same families, and there is no extra-large layout.

The **Metric** widget is configured the Apple way. The person long-presses the widget, chooses Edit Widget and picks one of the 10 metrics. Under the hood this uses `AppIntentConfiguration` with a `MetricChoice` enum, and the default is Energy.

### Lock Screen accessories (iPhone and iPad)

| Widget | Circular | Rectangular | Inline |
| --- | --- | --- | --- |
| Energy | gauge 0-100 with the score | score, band word, "As of" | "Energy 72 · Good" |
| Next workout | — | workout title, "2 of 4", exercises and sets | "Upper A · 2 of 4" |
| Train / Resume | dumbbell icon, or "Resume" while a session runs | — | — |
| Weekly training | ring of done over target, with "3/4" | — | "3 of 4 this week" |
| Sleep | asleep time | asleep time and score | "Slept 7h 15m" |
| Steps | steps | — | "6,400 steps" |
| Resting HR | bpm | — | "Resting 54 bpm" |
| HRV | ms | — | "HRV 62 ms" |

The fixed home screen kinds also carry their accessory families where the table lists them (Energy, Next workout, Weekly training and Sleep). Train, Steps, Resting HR and HRV are accessory-only kinds, which makes 17 widget kinds in all. Taps use the same destinations as Android. Train opens `workout/active` while a session runs and `train` otherwise.

## States

The states are the same as Android:

- No snapshot: "Open BeyondRep to set up".
- Health not connected.
- Expired at `expires_at_utc`: health values show "—" with "Open BeyondRep to update".
- Stale: values show an "As of" note. Energy uses its own `as_of_utc`.
- Missing values: "—", never 0.
- After the week rolls over on Sunday, the week, volume and streak values show "—".
- While a session runs, the widget shows only Resume and that session's title.

On iOS the timeline handles both expiry and the Sunday rollover exactly (see Refresh).

**Locked device (ADR-0024 decision 6):**
- Every health and energy value carries `.privacySensitive()`. The system redacts those values on the Lock Screen while the device is locked, and on the home screen when the person has turned that on.
- Training values (workout titles, counts and week) are not health data and stay visible.

## Architecture

### Targets and files

- **New widget extension target `BeyondRepWidgets`**, bundle id `in.beyondrep.app.widgets`, embedded in Runner.
  - A new idempotent script, `tool/embed_widget_target.rb`, adds it to `Runner.xcodeproj` using the same xcodeproj gem and pattern as `tool/embed_watch_target.rb` (ADR-0004). The project file is generated output, never hand-edited.
  - Sources live in `apps/mobile/ios/BeyondRepWidgets/`.
  - No signing team or profile goes in the repository.
- **Extension deployment target iOS 17.0.** The app stays on 15.0.
  - iOS 17 is the floor for `containerBackground`, `AppIntentConfiguration` and interactive-safe layouts, and it avoids a second set of iOS 16 code paths.
  - People on iOS 15 or 16 simply don't see the widgets. (My call. Say if you want iOS 16 Lock Screen support. It would need a legacy SiriKit intent for the Metric widget.)
- **Pure Swift package `apps/mobile/ios/Packages/BeyondRepWidgetCore`.** It holds the snapshot reader (strict, like the Kotlin one), formatting, links, per-widget content and refresh times. It contains no SwiftUI and no WidgetKit.
  - It is tested with `swift test` against the contract fixtures.
  - The extension target compiles these sources by reference, the same way the watch target uses BeyondRepWatchCore, so the project gets no Swift Package Manager dependency.
- **App Group `group.in.beyondrep.app`** goes on Runner and on the extension, through the entitlements files.

### Storage (implements the iOS half of PR 1)

`SceneDelegate`'s `publish` and `clear` currently answer `notImplemented`. They will:

- Write `<App Group container>/widgets/snapshot.json` atomically, with file protection `completeUntilFirstUserAuthentication` and `isExcludedFromBackup = true` (ADR-0024 decision 5).
- Delete it on `clear`.
- Call `WidgetCenter.shared.reloadAllTimelines()` after both.

The work runs off the main thread, and errors are code-only with nothing logged, the same as the Android bridge. The Dart side does not change.

### Refresh

- Each widget's timeline provider reads the file once and returns entries for now, for `expires_at_utc` and for the next local Sunday 00:00 (the earlier ones that lie in the future), with policy `.never`.
- The app's publish reloads the timelines. No polling and no background health reads are added.
- Because the expiry entry is scheduled by the system, values turn to "—" at midnight even if the app is never opened. iOS has no force-stop gap like Android's.

### Appearance

- The Performance V2 tokens are the same as Android: metric colours in light and dark, a big number with a small unit, and "—" in secondary ink. The low energy band adds the amber tag. The widget background is the surface colour via `containerBackground`.
- System tinting and vibrancy: key numbers use `.widgetAccentable()`. The Lock Screen's vibrant mode drops colour by design.
- Dynamic Type is supported up to the largest size that still fits. Secondary lines are dropped before anything is clipped, the same as Android.
- VoiceOver gets one combined label per widget, using the same spoken forms as Android, for example "Energy 72, good, as of 8:42".

### Taps

- `widgetURL` covers the whole widget. `Link` covers the parts of medium and large widgets (for example, Resume versus the next workout).
- The URLs are exactly the PR 1 allowlist. A tool test checks that the Swift link list equals the Kotlin `Links.ALL_STATIC` list.
- `SceneDelegate` already delivers these links (PR 1), whether the app is cold or warm.

### Strings and wording

- All user-visible English lives in one `WidgetStrings.swift` table, keyed by the same `TextRes` names as Android.
- `tool/test_widget_strings.py` is extended to read it and apply the same guards: no "plan" or "planned", no "readiness", no weekday-program wording and no "Rest day".

## Testing

- **`swift test` for BeyondRepWidgetCore** covers:
  - The reader against every valid and invalid fixture.
  - Formatting.
  - The link list.
  - Every widget kind in every state (the same cases as the Kotlin `WidgetContentTest`, with the same expected strings).
  - Timeline entry dates across midnight, a Sunday and a time zone change.
- **CI** (`watchos_smoke.yml`, macos-15):
  - The `watch` job gets a second `swift test --package-path apps/mobile/ios/Packages/BeyondRepWidgetCore`.
  - `ios-with-watch` builds the app, which now includes the extension, and asserts that the `.appex` is embedded with the right bundle id and extension point.
- **`tool/test_widget_embedding.py`** checks:
  - The target, the bundle id, the deployment target, `com.apple.widgetkit-extension`, and the App Group in both entitlements files.
  - That no signing team is present.
  - That the embed script is idempotent (when Ruby and the gem are available).
- **Device checks in RELEASE.md** (none run in this PR):
  - Add, resize and remove each widget, on iPhone and on iPad.
  - Lock Screen while locked and unlocked.
  - StandBy.
  - Light, dark and tinted modes.
  - Largest text and VoiceOver.
  - Midnight expiry and Sunday rollover with the app closed.
  - Each tap, cold and warm.
  - Metric edit.
  - Sign-out and account switch.
  - Before first unlock after a restart: the set-up state shows, because the file is protected.

## Apple setup Adi does (after the code is done, before the next TestFlight build from main)

1. In Certificates, Identifiers & Profiles:
   - Create the App Group `group.in.beyondrep.app`.
   - Enable App Groups on the App ID `in.beyondrep.app` and tick that group.
   - Create the App ID `in.beyondrep.app.widgets` with App Groups enabled and the same group ticked.
2. Regenerate the App Store profile `beyondrep_app_store`, since the App ID changed, and create a new App Store profile `beyondrep_widgets_app_store` for `in.beyondrep.app.widgets` with the "Apple Distribution" certificate.
3. Upload both profiles to Codemagic.
4. Add `beyondrep_widgets_app_store` to the TestFlight workflow's `provisioning_profiles` in `codemagic.yaml`. I'll leave the exact diff in the PR description, because the repository rules need owner approval for signing references.

**Until steps 1 to 4 are done, a TestFlight build from main fails at code signing of the archive** (Runner's profile lacks the App Group entitlement and the extension has no profile), not at export. Merging is safe, but the next TestFlight build depends on this setup.

## Non-goals

- No Apple Watch widgets (PR 4).
- No interactive widget buttons: a tap only opens the app, and a widget never starts a workout (PR 1 decision).
- No Live Activities or Control Center controls.
- No contract or Dart change, apart from what the bridge needs, and that needs none.

## Risks

- The extension and signing are new to the Codemagic job. Signed export is verified only when Adi runs TestFlight.
- Two copies of the content rules exist, in Kotlin and in Swift. Parity is kept by the shared fixtures and identical expected strings in both test suites.
- I can't build iOS in the cloud container, so the macOS CI build is the first compile.
