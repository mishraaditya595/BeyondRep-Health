# Production monorepo layout — implementation guide

**Decision:** [ADR-0004](adr/0004-production-monorepo.md). Mobile Flutter, native Apple Watch and native Wear OS have separate build boundaries and a shared **language-neutral event contract**, not shared database files.

| Path | Owner | What builds |
| --- | --- | --- |
| `apps/mobile/` | Flutter team/agents | Android/iOS app, adaptive phones/iPads/tablets |
| `apps/mobile/ios/BeyondRepWidgets/`, `apps/mobile/ios/Packages/BeyondRepWidgetCore/` | Flutter/Swift agents | iPhone and iPad WidgetKit extension (iOS 17+) and its pure-Swift core package, embedded in Runner by `tool/embed_widget_target.rb` |
| `apps/watch_os/` | Swift/watch team | SwiftUI sources + XcodeGen watch **proof target**; the same sources are embedded in Runner by `tool/embed_watch_target.rb` |
| `apps/watch_os/Sources/Widgets/` | Swift/watch team | Apple Watch WidgetKit extension `BeyondRepWatchWidgets` (watchOS 10, complications and Smart Stack); its sources are embedded in Runner by `tool/embed_watch_target.rb` and excluded from the watch app target |
| `apps/wear_os/` | Kotlin/watch team | Gradle/Compose watch app artifact; complications in `app/.../complication/`, Tiles in `tiles/`, passive Health Services data in `passive/` |
| `apps/website/` | Site/agents | Static Astro marketing and legal site for beyondrep.in (privacy, account deletion, terms, support); deployed by Cloudflare Pages |
| `catalog/` | Content reviewers | Shared training catalogue source (JSON), schema, release lock and changelog; see [CATALOG.md](CATALOG.md) |
| `catalog/images/` | Content reviewers | `mapping.json`: which Free Exercise DB drawing belongs to which exercise (ADR-0025); built and uploaded by `scripts/exercise_images_build.py` and the manual `supabase-storage` Codemagic job; no image files in Git |
| `catalog/coverage/` | Content reviewers | Free Exercise DB coverage map: one row per in-scope source movement and where it landed (existing exercise, alias, new exercise or a later stage); checked by `tool/test_catalog_coverage.py` |
| `contracts/` | Shared protocol reviewers | Language-neutral JSON Schemas, fictional fixtures and replay cases: `workout_sync/v1` and `v2`, `watch_link/v1`, `widget_snapshot/v1`, `program_backup/v1` and `v2` |
| `supabase/` | Cloud/data reviewers | Versioned sync/progress/restore/deletion migrations, RLS, workout-only backup and server-only Auth deletion function |
| `packages/` | Dart domain team | Only actual reusable Dart packages; currently none |
| `experiments/` | Research agents | FlutterWear/FlutterWatch proof-of-concepts, excluded from release |
| `prototypes/` | Design team | HTML reference, unchanged |
| `docs/` | All | Architecture, privacy, agent review and release gates |

## Bootstrapping and verification

The bootstrap PR moved Flutter sources and configuration into `apps/mobile/` and committed native Android/iOS runners and `pubspec.lock`. Normal CI **must not regenerate project files**. If re-creating a platform runner is unavoidable, do so deliberately with a pinned Flutter SDK from `apps/mobile`, inspect the generated diff and preserve approved bundle identifiers/signing. Release builds still require native/device QA.

Wear OS uses native Gradle/JDK 17 and a committed official Gradle Wrapper. watchOS uses XcodeGen for a **temporary watch-only proof target**, but it is not the companion package. The companion target `BeyondRepWatch` is added to Flutter Runner's `Runner.xcodeproj` by `tool/embed_watch_target.rb` (idempotent, committed output) and references `apps/watch_os` sources by path with no Swift duplication; signing and device pairing remain unverified. See [watchOS README](../apps/watch_os/README.md). Likewise the widget extension target `BeyondRepWidgets` is added to `Runner.xcodeproj` by `tool/embed_widget_target.rb` (idempotent, committed output); it references `apps/mobile/ios/BeyondRepWidgets/` sources and compiles the sources of the local package `apps/mobile/ios/Packages/BeyondRepWidgetCore` by reference (no SwiftPM dependency), and reads the snapshot from the App Group container. Its signing needs the Apple setup in [RELEASE.md](RELEASE.md).

## Constraints and release gates

- No phone watch service, HealthKit/Health Connect permissions, database encryption or Firebase automatic collection added as part of moving folders.
- Watch local recording/outbox and two-stage ACK must be implemented in later work; placeholder UI must say so.
- Do not introduce a fake `android/`, `ios/` or watchOS Xcode `pbxproj` by writing guessed native files by hand; use and review generated tool output.
- Mobile Android debug build, Flutter formatting/analyzer/tests, Wear Gradle debug compile, protocol fixtures, macOS iOS/watchOS builds, physical watches, signing/archiving, background workout and privacy tests are distinct gates.
- If the watchOS standalone proof target is replaced by final companion target, keep the single source in `apps/watch_os/Sources`.
