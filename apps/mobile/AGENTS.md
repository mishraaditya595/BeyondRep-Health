# Flutter mobile agent instructions

Inherited rules: ../../AGENTS.md. The Flutter project root is **apps/mobile**, not repository root.

- Flutter 3.47.7; package name `beyondrep`; Riverpod for state/DI; go_router for navigation; ObjectBox for durable workout and bounded permitted cache.
- Run Flutter commands from here (full list in the root `AGENTS.md`).
- iOS and Android runners are version controlled. Never overwrite native project files with `flutter create` during routine feature work.
- The watch target is embedded in `ios/Runner.xcodeproj` by `tool/embed_watch_target.rb`; watch Swift files live only in `../watch_os/Sources`, never in the Runner.
- The widget extension target `BeyondRepWidgets` is embedded in `ios/Runner.xcodeproj` by `tool/embed_widget_target.rb`; its Swift lives in `ios/BeyondRepWidgets/` and the pure-Swift core in `ios/Packages/BeyondRepWidgetCore/`. Link and string parity with Android is pinned by `tool/test_widget_*.py`.
- Signed-off native plugin changes require real device smoke checks, permissions and telemetry default-off validation.
- **UI components:** reuse `lib/core/design/` (`NsTextField`, `NsDropdown`, `NsChip`, `NsDialog`, `showNsConfirm`, `showNsDialog`, `showNsSheet`, `pushNsFullPage` (full-page pickers such as the exercise picker), `showNsMessage`, `NsListCard`, `NsListRow`, `NsMenuChip`, `NsTag`, `InsightCard`, `StatTile`, `NsMonthCalendar`, `NsCheckButton`, `PageHeader`, `NsBackButton`, `SectionHeading`). Do not hand-roll or restyle inputs, dialogs, sheets, chips or snackbars inside a feature; extend the kit first. `test/design_kit_guard_test.dart` fails on raw Material controls in `lib/features`.
