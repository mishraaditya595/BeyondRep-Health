# Weight unit setting (kg or lb)

Goal: one app-wide choice of kilograms or pounds. Decision: [ADR-0028](../../adr/0028-weight-unit-setting.md).

Data owner: the choice is a device preference (SharedPreferences `weight_unit`), not synced, not account data. Sets keep storing integer grams plus the unit they were typed in; body weight is still written to HealthKit/Health Connect in kilograms. No migration, contract, permission or Supabase change.

Steps (each test first):

1. `WeightUnitSetting` notifier, default kg, persists and reloads; a choice made before the load finishes wins. Check: `test/core/units/weight_unit_setting_test.dart`.
2. Account page "Weight unit" dropdown. Check: `test/account/account_sync_page_test.dart`.
3. Set sheet: a set with no load yet starts in the chosen unit; the load column header follows the chosen unit while no set has a load. Check: `test/train/` set sheet tests.
4. `watchLoadUnit` returns the chosen unit, so watches and home widgets follow it; they republish when it changes. Check: watch snapshot and widget snapshot tests.
5. Progress page totals and trends show in the chosen unit. Check: progress page test.
6. Body weight shown, trended and logged in the chosen unit (20 to 400 kg, which is 44.1 to 881.8 lb). Check: `test/health/weight_entry_test.dart`, body card and log sheet tests.
