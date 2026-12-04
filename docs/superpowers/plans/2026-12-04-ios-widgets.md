# iPhone and iPad widgets (#83 PR 3) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A WidgetKit extension with 17 widget kinds (13 home screen incl. a configurable Metric widget, plus Lock Screen accessories) drawing the PR 1 snapshot from an App Group file, with the same states and tap links as Android.

**Architecture:** A pure Swift package `BeyondRepWidgetCore` ports the Android pure layers (reader, format, links, content, refresh times) and is tested with `swift test`. `SceneDelegate` writes the snapshot to the App Group and reloads timelines. A script-generated extension target compiles the core sources by reference and renders content with SwiftUI.

**Tech Stack:** Swift 5.10+/Xcode on macos-15 CI, WidgetKit, SwiftUI, AppIntents (iOS 17), XCTest, Ruby xcodeproj gem (pinned in `tool/Gemfile.lock`).

**Spec:** `docs/superpowers/specs/2026-12-04-ios-widgets-design.md`. Reference implementation to port: `apps/mobile/android/app/src/main/kotlin/in/beyondrep/app/widgets/` (`Snapshot.kt`, `SnapshotReader.kt`, `Format.kt`, `Links.kt`, `WidgetContent.kt`, `RefreshTime.kt`) and its tests in `apps/mobile/android/app/src/test/kotlin/in/beyondrep/app/widgets/`.

## Global Constraints

- No Swift toolchain in the cloud container (download.swift.org blocked). Swift compiles and tests only in GitHub CI (`watchos_smoke.yml`, macos-15) on the draft PR. Ruby 3.3 and rubygems.org are available locally for the embed script. Write Swift conservatively (Foundation, XCTest, SwiftUI/WidgetKit iOS 17 APIs only) and list uncertain APIs in each report.
- Core package path `apps/mobile/ios/Packages/BeyondRepWidgetCore` (`Package.swift`, platforms iOS 17 / macOS 14, target `BeyondRepWidgetCore`, test target `BeyondRepWidgetCoreTests`). No SwiftUI/WidgetKit/UIKit imports in the core. Tests load fixtures from `contracts/widget_snapshot/v1/fixtures` via a path relative to `#filePath`.
- Extension: target `BeyondRepWidgets`, bundle id `in.beyondrep.app.widgets`, product type app-extension, `NSExtensionPointIdentifier = com.apple.widgetkit-extension`, deployment target `17.0`, sources in `apps/mobile/ios/BeyondRepWidgets/`, entitlements `apps/mobile/ios/BeyondRepWidgets/BeyondRepWidgets.entitlements`. Runner stays at iOS 15.0. No `DEVELOPMENT_TEAM`, profile or signing identity in the repo.
- App Group `group.in.beyondrep.app` in both `Runner/Runner.entitlements` and the extension entitlements. Snapshot path `<container>/widgets/snapshot.json`; written atomically, `FileProtectionType.completeUntilFirstUserAuthentication`, `isExcludedFromBackup = true`. The extension only reads it. Nothing logged except error type names.
- Content parity: the same rules, `TextRes` names and English strings as the Kotlin layer (copy the English from `TextRes` doc comments in `WidgetContent.kt` and `res/values/strings.xml`). Missing shows "—" (U+2014), never 0. Low energy band uses the amber tag. Stale energy "As of" uses the energy block's `as_of_utc`; other stale notes use `generated_at_utc`. Week/volume/streak show "—" after the Sunday rollover. Active session shows only Resume + its title.
- Wording: no "plan"/"planned", "readiness", weekday-program wording or "Rest day" in user-visible strings.
- Colours (dark / light): surface `#171E24`/`#FFFFFF`; ink `#F5F7F6`/`#172B22`; secondary ink `#A5B0B8`/`#586E62`; amber `#FFD18B`/`#896123`; training `#D6FF60`/`#3D7A12`; energy `#4EE6B0`/`#0A7A58`; sleep `#C1A9FF`/`#6650AB`; heart `#FF6B6B`/`#C0282D`; activity `#FFA24A`/`#A84E00`; body `#FF8AC2`/`#A8327A`; time `#FFD54A`/`#8A6400`.
- Links: exactly `beyondrep://open/` + `today`, `train`, `workout/active`, `workout/next?id=<uuid>`, `progress`, `recovery`, `health`, `health/energy`, `health/sleep`, `health/heart`, `health/activity`, `health/body`.
- Health and energy values in views carry `.privacySensitive()`; training values do not.
- Keep green before each commit: `python3 -m unittest discover -s tool -p 'test_*.py'`; Dart untouched (if touched: format, analyze, test).

## Review Focus

1. App Group container unavailable (nil URL, e.g. entitlement missing in a dev build): `publish` reports a code-only error and the widget shows the set-up state; no crash. Test in Task 3 (source assertion) and Task 1 (`readMissingFileIsNil`).
2. File unreadable before first unlock after restart: reader returns nil → set-up state, not a crash or stale cache. Covered by Task 1 reader returning nil on any I/O error.
3. Time zone change after publish: timeline entry for the Sunday rollover computed in the zone at read time; `expires_at_utc` entry is absolute. Test in Task 2 (`refreshDatesAcrossZoneChange`).
4. Lock Screen while locked: health numbers redacted, training text visible. Pinned by a source tool test in Task 4 that every view rendering a `HealthValue` applies `.privacySensitive()`.
5. Swift vs Kotlin drift: same fixture cases produce the same strings. Task 2 ports every `WidgetContentTest` case with identical expected strings.

---

### Task 1: Core package, reader, formatting, links, CI step

**Files:** Create `Packages/BeyondRepWidgetCore/Package.swift`, `Sources/BeyondRepWidgetCore/{Snapshot.swift,SnapshotReader.swift,Format.swift,Links.swift}`, `Tests/BeyondRepWidgetCoreTests/{SnapshotReaderTests.swift,FormatTests.swift,LinksTests.swift,Fixtures.swift}`. Modify `.github/workflows/watchos_smoke.yml` (`watch` job: add step "Test BeyondRepWidgetCore package" running `swift test --package-path apps/mobile/ios/Packages/BeyondRepWidgetCore`; make the `changes` filter for that job also trigger on `apps/mobile/ios/**` and `contracts/widget_snapshot/**` if it doesn't already). Modify `tool/test_widget_platform_config.py` or add `tool/test_widget_links_parity.py`.

**Interfaces (Produces):** Swift mirrors of the Kotlin types with Swift naming (`Snapshot`, `LoadUnit`, `Training`, `ActiveSession`, `NextWorkout`, `Week`, `RecoveryGroup`, `LatestWorkout`, `Health`, `Energy` enum with `.scored(score:band:headline:asOf:)` / `.learning(daysLeft:)`, `Band`, `Sleep`, `Heart`, `Activity`, `Body`), all `public`, `Equatable`. `public enum SnapshotReader { static func parse(_ data: Data) -> Snapshot?; static func read(url: URL) -> Snapshot? }` with the same strictness as `SnapshotReader.kt`. `public enum Format` with `missing = "—"`, `duration(minutes:)`, `count(_:locale:)`, `weight(kg:unit:locale:)`, `volume(_:unit:locale:)`, `clock(_:zone:uses24h:)` matching `Format.kt` outputs. `public enum Links` with the same functions and `allStatic`.

- [ ] Step 1: Port the Kotlin tests for reader, format and links to XCTest with identical cases and expected values (every valid fixture parses, every invalid one is nil, `fullFixtureValues`, `learningEnergy`, truncated → nil, deep nesting → nil, `readMissingFileIsNil`, format cases, `nextLinkCarriesUuid`, `allStatic` list).
- [ ] Step 2: Tool test `test_swift_links_match_kotlin`: parse the static link suffixes from `Links.swift` and `Links.kt` with a regex and assert equal lists.
- [ ] Step 3: Implement with `JSONSerialization` and explicit key-set checks (reject unknown keys, NSNull, wrong types incl. Bool-as-number, ranges, sizes as in Kotlin). 
- [ ] Step 4: Tool suite green; commit. Swift verification happens on the draft PR's `watch` job (controller pushes).

### Task 2: Content, strings table, refresh times

**Files:** Create `Sources/BeyondRepWidgetCore/{WidgetContent.swift,TextRes.swift,WidgetStrings.swift,RefreshTime.swift}` (split WidgetContent per kind if >500 lines), tests `WidgetContentTests.swift`, `RefreshTimeTests.swift`. Modify `tool/test_widget_strings.py` to also check `WidgetStrings.swift`: every `TextRes` case has an English entry, entries equal the Android strings for the same names (parse `strings.xml` `widget_*` names mapped through the Kotlin `TextRes.stringId()` mapping, or compare English text sets), and the wording guards apply.

**Interfaces:** Consumes Task 1. Produces `public enum WidgetKind` with the 13 Android kinds plus `train`, `steps`, `restingHR`, `hrv` (accessory-only); `public enum Metric: String, CaseIterable` (same 10 keys); `public struct ContentInputs(snapshot:now:zone:locale:)`; `public enum WidgetContent` functions per kind returning the same shapes as Kotlin (`Content.noSnapshot` / `.ready(body, footer, link)`), `Text(res:args:)` values; `public enum WidgetStrings { static func english(_ text: Text) -> String }`; `public enum RefreshTime { static func entryDates(snapshot:now:zone:) -> [Date] }` returning now plus the future ones of `expiresAt` and next local Sunday 00:00, sorted, de-duplicated.

- [ ] Step 1: Port every `WidgetContentTest` and `RefreshTimeTest` case with the same expected strings; add `refreshDatesAcrossZoneChange` and accessory-kind cases (train link `workout/active` while active else `train`; steps/rhr/hrv missing → "—"; inline strings "Energy 72 · Good", "3 of 4 this week", "Slept 7h 15m", "6,400 steps", "Resting 54 bpm", "HRV 62 ms").
- [ ] Step 2: Implement; tool suite green; commit.

### Task 3: App Group storage in the app

**Files:** Modify `apps/mobile/ios/Runner/SceneDelegate.swift` (`WidgetLinkBridge` gains `publish`/`clear` on a serial background queue; reply on main; `FlutterError(code: "failed", message: nil, details: nil)` on failure; `WidgetCenter.shared.reloadAllTimelines()` after success, guarded by `#available(iOS 14, *)` and `import WidgetKit`), `Runner/Runner.entitlements` (add `com.apple.security.application-groups` = [`group.in.beyondrep.app`]). Update the file header comment. Test: `tool/test_widget_platform_config.py` additions (entitlement present; source pins atomic write `.atomic`, file protection `completeUntilFirstUserAuthentication`, `isExcludedFromBackup`, App Group id, `reloadAllTimelines`, no `print(`/`NSLog`/`os_log` in the bridge).

- [ ] Steps: failing tool tests → implement → tool suite green → commit.

### Task 4: Widget extension target and views

**Files:**
- Create `tool/embed_widget_target.rb` (pattern of `tool/embed_watch_target.rb`: idempotent; creates/syncs target `BeyondRepWidgets`; references `apps/mobile/ios/BeyondRepWidgets/*.swift` and `Packages/BeyondRepWidgetCore/Sources/BeyondRepWidgetCore/*.swift` by path; Info.plist and entitlements paths; build settings: `PRODUCT_BUNDLE_IDENTIFIER`, `IPHONEOS_DEPLOYMENT_TARGET = 17.0`, `TARGETED_DEVICE_FAMILY = "1,2"`, `SWIFT_VERSION = 5.0`, `CODE_SIGN_ENTITLEMENTS`, `INFOPLIST_FILE`, `CURRENT_PROJECT_VERSION`/`MARKETING_VERSION` inherited from Flutter like the watch target does, `APPLICATION_EXTENSION_API_ONLY = YES`; adds an "Embed Foundation Extensions" copy phase (dst subfolder plugins) to Runner and a target dependency; no signing team). Run it locally with `bundle exec` (install gems from `tool/Gemfile.lock`) and commit the generated `project.pbxproj`.
- Create `apps/mobile/ios/BeyondRepWidgets/`: `Info.plist` (`NSExtension` → `NSExtensionPointIdentifier`), `BeyondRepWidgets.entitlements` (App Group), `BeyondRepWidgetsBundle.swift` (`@main` WidgetBundle, nested bundles to stay within builder limits), `SnapshotProvider.swift` (TimelineProvider reading the App Group file via `SnapshotReader.read`, entries at `RefreshTime.entryDates`, policy `.never`; placeholder and snapshot use the no-snapshot content), `MetricIntent.swift` (`AppEnum` `MetricChoice` with the 10 metrics, `WidgetConfigurationIntent` with default energy, `AppIntentTimelineProvider`), `Theme.swift` (colour tokens with light/dark via `Color(UIColor { trait in ... })`), `Components.swift` (card, metric value big number + small unit with `.widgetAccentable()`, week dots, load bar, state message), one `<Kind>Widget.swift` per kind with `supportedFamilies` from the spec tables, `widgetURL` for the whole widget and `Link` for sub-areas, `containerBackground(for: .widget)` with the surface colour, VoiceOver `accessibilityElement(children: .combine)` + label from content descriptions, `.privacySensitive()` on every health/energy value.
- Modify `.github/workflows/watchos_smoke.yml` `ios-with-watch`: after the watch assertion, assert `Runner.app/PlugIns/BeyondRepWidgets.appex` exists and its Info.plist has `CFBundleIdentifier = in.beyondrep.app.widgets`, `NSExtension.NSExtensionPointIdentifier = com.apple.widgetkit-extension`, and the same `CFBundleShortVersionString`/`CFBundleVersion` as the app.
- Create `tool/test_widget_embedding.py`: target name, bundle id, deployment target 17.0, extension point, App Group in both entitlements, embed phase present, no `DEVELOPMENT_TEAM`, every Swift file in `BeyondRepWidgets/` is referenced, idempotency check when Ruby + gem available (copy of the project, re-run, no diff), `.privacySensitive()` source check for health views (Review Focus 4). Update `tool/test_watch_embedding.py` allowlists if the new folder trips its checks.

- [ ] Steps: failing tool tests → script + run → extension sources → tool suite green → commit (separate commits for script/pbxproj and views).

### Task 5: Docs

**Files:** `docs/RELEASE.md` (section "iPhone and iPad widgets (#83 PR 3)": implemented in source; no DB job; Apple setup prerequisite before the next TestFlight build — copy the 4 steps from the spec; device checks not run: each widget add/resize/remove on iPhone and iPad, Lock Screen locked vs unlocked (health hidden), StandBy, light/dark/tinted, largest text, VoiceOver, midnight expiry and Sunday rollover with app closed, each tap cold and warm, Metric Edit Widget, sign-out and account switch, before first unlock after restart), `docs/ROADMAP.md`, ADR-0024 status line, `docs/REPOSITORY_LAYOUT.md` (new `BeyondRepWidgets/`, `Packages/BeyondRepWidgetCore`, `tool/embed_widget_target.rb`), `docs/HEALTH_DATA.md` and `docs/PRIVACY_POLICY_INPUTS.md` (iOS widgets in source, Lock Screen redaction), `apps/mobile/AGENTS.md` if it lists iOS sources, `docs/CODEMAGIC.md` (the extension profile prerequisite).
- [ ] Steps: edit, tool suite + `flutter analyze` green, commit.
