# ADR-0024 — On-device widget snapshot

**Status: accepted by the owner (decision card, project thread, 2026-12-04); implemented in source (PR 1 foundation). Android widgets implemented in source (PR 2). iPhone and iPad widgets implemented in source (PR 3). Watch complications and Wear OS Tiles implemented in source (PR 4).** Issue: [#83](https://github.com/mishraaditya595/BeyondRep-Health/issues/83). Design: [widgets foundation](../superpowers/specs/2026-12-04-widgets-foundation-design.md).

**Amends:** [ADR-0008](0008-daily-health-summary-reads.md) and [ADR-0009](0009-health-insights-trends.md) ("no on-disk cache of health values"), [ADR-0013](0013-energy-score.md) (energy "never stored") and [HEALTH_DATA.md](../HEALTH_DATA.md), for the widget snapshot only.

## Context

Home screen widgets, Lock Screen accessories, complications and Tiles are drawn by the operating system while the app is not running, so they can only show what the app has saved. The owner chose a hybrid widget catalogue that includes energy, sleep, heart, activity and weight. Until now health values and the energy score were computed in memory and never stored on the phone. ADR-0012 decision 4 already lets the watches keep today's `health_snapshot`, cleared at midnight and on sign-out.

## Decision

1. The phone may store one **display-only widget snapshot** (`contracts/widget_snapshot/v1`) per device, for the signed-in account only. It may hold today's energy score, band and short headline, last night's sleep, today's resting heart rate, HRV, steps and active energy, and the latest weight with its date, besides training data.
2. Every value is computed by the app's existing code. The snapshot holds results, never samples, baselines, the energy tuning history or any input to a score.
3. Health and energy values expire at the next local midnight (`expires_at_utc`); after that the widgets show them as missing. A missing value is absent, never 0.
4. The snapshot is deleted on sign-out, account switch and account deletion before another account's data is published, and its health part is removed when health access is disconnected or a read reports access revoked.
5. Storage is app-private and excluded from OS backups and device transfer: Android `noBackupFilesDir`; iOS an App Group container shared only with BeyondRep's own widget extensions, file protection until first unlock, excluded from backup.
6. Health values are hidden while the device is locked where the platform supports it (iOS `.privacySensitive()` on the Lock Screen and in locked widgets; Apple Watch redaction). Wear OS watch faces cannot redact, so Wear OS complications show health values on the face (owner decision 2026-12-05, like the system's own heart rate and steps complications), and show nothing before the first unlock because the stored values are encrypted until then. The Apple Watch redacts: health complications use `.privacySensitive()`. The watches keep their own copies under ADR-0012 decision 4 (Apple Watch file) and ADR-0015 (Wear `passive_today`), not the phone snapshot.
7. The snapshot is never synced, backed up to Supabase, exported, logged or sent to telemetry. It is not a health cache: the app never reads it back to show values in its own screens.

## Consequences

- Widgets work without opening the app, within a day's freshness; energy and sleep update only after the app runs that day (no background health reads are added).
- Midnight expiry relies on WorkManager. After a force-stop, aggressive battery optimisation or an OEM task killer, yesterday's health values can stay on the home screen until the app next opens.
- Store privacy answers must mention that health summaries are shown in widgets on the device. `docs/PRIVACY_POLICY_INPUTS.md` gets a line in PR 1.
- Apple widget extensions need an App Group and their own App IDs and profiles (PR 3 and PR 4).

## Amendment 2026-12-09: background refresh of steps and active energy

Owner decision (project thread, 2026-12-09, option "B now, A later"): the phone may refresh today's **steps and active energy only** while the app is closed. A small native reader (iOS: HealthKit observer queries with background delivery; Android: a 15 minute WorkManager task reading Health Connect) patches `health.activity` inside the existing snapshot file and redraws the widgets. It touches nothing else in the file (`generated_at_utc`, energy, sleep, heart and training stay as the app wrote them), only when the file already has connected health for today and has not expired, and a reading that is missing leaves the key as it was (never 0). Values are written under the same storage rules (decision 5) and are never logged or kept elsewhere. This replaces "no background health reads are added" for these two values only. Energy, sleep, heart rate, HRV and weight still update only when the app runs; refreshing them in the background (rebuilding the whole snapshot) is a separate later decision.

New platform permissions (owner approval needed for Apple App ID and Google Play): iOS `com.apple.developer.healthkit.background-delivery` on `in.beyondrep.app`; Android `READ_HEALTH_DATA_IN_BACKGROUND`, requested next to the history permission. On iOS, HealthKit data cannot be read while the phone is locked, so a refresh may only land after the next unlock. A background wake does nothing unless the file already holds connected health. Android's Health Connect has no push, so the task runs about every 15 minutes at the system's discretion, and only when that permission is granted.

