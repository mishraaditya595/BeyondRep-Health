# ADR-0028 — Weight unit setting (kilograms or pounds)

**Status: proposed for the owner's review (in source). Not released or device-verified.** Plan: [weight unit setting](../superpowers/plans/2026-12-15-weight-unit.md).

**Amends:** [ADR-0016](0016-log-weight-to-health-platforms.md) decision 2 and its consequence "pounds ... need a new ADR": body weight can now be typed and shown in pounds. Does not alter ADR-0003 ownership, ADR-0005 backup scope, ADR-0012 watch rules or ADR-0014 Health export.

## Context

Sets could already be typed in pounds: a set stores whole grams plus the unit it was typed in (`input_unit`), the server accepts `kg` and `lb`, and the watches and home widgets render pounds when told to. But there was no app-wide choice. New sets always started in kilograms and had to be switched one by one in the set options, Progress followed the unit of the latest loaded set, the watches and widgets guessed from history, and body weight was kilograms only. Someone who trains in pounds had no way to say so once.

## Decision

1. **One device setting.** Account page, "Weight unit": Kilograms (kg) or Pounds (lb). Default kilograms. Stored in SharedPreferences (`weight_unit`), on this device only: not synced, not in backups or exports, no migration and no contract change. A second device keeps its own choice.
2. **Sets.** A set with no load yet is typed in the chosen unit, and the load column header follows it while no set in the exercise has a load. A set that already has a load keeps the unit it was typed in. Storage stays whole grams with `input_unit`, so nothing already logged is converted or rounded. The per-set "Load unit" option stays.
3. **Watches and home widgets.** The unit sent to the Apple Watch, Wear OS and the home screen widgets is the setting, not a guess from history, and they are refreshed when it changes. In a phone-led workout the watch follows, a set with no load is sent in the chosen unit; the phone's mirror of a watch-led workout types empty sets in it too. The watch's pound step stays 2.5 lb. The widget snapshot's `weight_kg` keeps whole grams (was 0.1 kg), so a weight typed in pounds shows the same pounds on the widget; no contract change.
4. **Progress.** Totals and trends on the Progress page show in the chosen unit. Pages about one logged set or one workout (history detail, an exercise's own history) still show each set in the unit it was typed in.
5. **Body weight.** The Today tile, Body card, Body page (weight, weekly change, lean mass) and the Log weight sheet use the chosen unit. Pounds are rounded to 0.1 lb when typed and converted to kilograms at 0.001 kg, so the same number shows again. The 20 to 400 kg range is unchanged (44.1 to 881.8 lb). Apple Health and Health Connect still receive and give kilograms; body fat stays a percentage.

## Consequences

- No Supabase, Codemagic or store step. The change ships with an ordinary app build and does not depend on any server deploy order.
- A watch or widget that last heard "kg" shows kilograms until the phone next publishes, which happens when the setting changes.
- An empty set whose unit was switched in its own options, then saved without a load, starts again in the setting's unit.
- Converting a whole workout's logged sets, a synced or account-wide unit, stones, and per-exercise units are out of scope.
- Status: implemented in source; device rows are open in [`docs/RELEASE.md`](../RELEASE.md#weight-unit-setting-device-checks-none-run).
