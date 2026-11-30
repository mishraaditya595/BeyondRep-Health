# Simplify BeyondRep for new users: design

Status: draft for Adi's review, 30 Nov 2026.
Inputs: Adi's screen recordings of Hevy and BeyondRep (30 Nov 2026, project files) and the findings note `ux-simplify/2026-11-30-recording-findings.md`. Hevy is a reference for UX patterns only. No Hevy branding, art, names or content is used.

## Why

Adi finds BeyondRep intimidating for someone new. The worst moments are creating a custom program, adding exercises to a day and starting a workout. Hevy feels readable and easy by comparison. The recordings show why:

- BeyondRep repeats itself. The energy card appears on Today, Train and Health, and both Today and Train lead with today's workout.
- There are too many ways to start a workout.
- A program day is edited through three screens: the program page, then a day sheet, then the workout editor and its Targets dialog.
- The logger puts status text, Pause/Finish/delete, Open on Apple Watch and a rest timer card above the first exercise.
- The UI uses engineering words. One is stale: "Cloud backup is not enabled in this phase".
- There is a lot of visual noise: uppercase eyebrows, a pill on every row, info icons on most tiles, and lime used for everything.

Programs are also tied to weekdays, while real people take rest days whenever they like.

Success: a new user can pick or build a program, start a workout and log sets without wondering where things are. Every screen has one obvious next action.

## Goals

1. Three tabs: **Today, Train, Progress**. Health folds into Today.
2. Train becomes a list of your program's workouts in order, each with its own Start.
3. Programs become an **ordered routine**, not a weekday schedule.
4. A program is created and edited on **one screen**, exercises included.
5. In the logger, the exercises come first. Its controls move into a small top bar, a ⋯ menu on each exercise and a rest bar at the bottom.
6. Plain words, less repetition and a calmer look on every screen.

## Non-goals

- New features beyond the restructure. #122-#126 are designed in their own thread (see Coordination).
- Exercise thumbnails or illustrations. We have no art for 240 exercises, and Hevy's art is off-limits. This is a later option.
- A guided onboarding tour or carousel.
- Changing health science (energy and sleep scores), sync rules or what is backed up, apart from the program shape below.
- Social features (feeds, followers).

## Anti-goals

- Copying Hevy's look, names or content.
- Hiding health so deep that BeyondRep feels like a plain logger. Health stays one tap from Today.
- Losing anyone's existing programs or workouts in the model change.
- Shipping an app build that sends the new program payload before the server accepts it.

## Approaches considered

**Depth of change.**
- A: calm the current screens and keep four tabs. Cheap, but it leaves the structural confusion (too many entry points, the day sheet, weekdays) in place.
- B: restructure in stages, starting with the A fixes. **Adi picked B.**

**Health tab.** Keep it as a calmer fourth tab, or fold it into Today. **Adi picked fold into Today**, so a new user has one place for "how am I today".

**Program schedule.** Keep weekdays, or switch to an ordered routine. **Adi picked routine**: "Some people can take random rest days… let's not associate one day to a particular workout."

**Routine storage.**
- A: keep the 7-slot week in storage and the wire format, and reinterpret it. No migration, but a cap of 7 workouts and a misleading shape.
- B: a true ordered list of any length, with backup payload v2, a server migration, an ADR and a catalogue schema change. **Adi picked B.**

## The design

### 1. Navigation

```
Today      Next workout card: name, exercise count, [Start]
           "Energy 74 · Good to train" (one line, tap → Health)
           Health tiles: Sleep, Steps, Resting HR, Workouts → Health page
           This week: dots for days trained
Train      [Quick workout]  [Start activity]
           Your program: Push Pull Legs              [Edit]
             Pull Workout   Pull-up, Row, …   NEXT   [Start]
             Legs           Squat, …                 [Start]
             Push           …                        [Start]
           Find a program  ·  Workouts  ·  Exercise library
Progress   unchanged in this redesign (calendar, history, muscle map)
Avatar     Account, sync, settings (as today)
```

- The bottom bar has three items. `/health` and its detail routes stay as pages pushed from Today, with no tab.
- The current Health tab content becomes the **Health page**: hero, cards, connect/allow banners, Save workouts to Apple Health, Disconnect. Detail pages are unchanged apart from the shared style rules in section 5.
- The energy score shows in full in exactly one place, the Health page, plus the one-line summary on Today. It no longer appears on Train or in the start card. The pre-workout low-energy note and "Better fit today" stay, because they are about acting on energy, not repeating it.
- The tablet two-column layouts follow the same content.
- With no program, Today and Train show one card: "Pick a program" (primary), "Build your own" and "Quick workout". This is the onboarding. There is no tour.

### 2. Train as a routine list

- Each workout in the active program is a card: name, the first few exercise names, and a full-width **Start**. The card after the last one finished from this program is marked **Next**, and its Start is the primary (lime) button. The other cards use a secondary style.
- Any card can be started. "Do a different workout" and its sheet are removed, because starting another card replaces them.
- Quick workout and Start activity become two equal buttons at the top. The start card's text links go.
- The browse entries (Programs, Workouts, Exercise library) sit below the routine as one compact row or list.
- Tapping a card opens the workout's detail, read-only with Start and Edit, similar to today's template detail.

### 3. Programs as an ordered routine

**Model.**
- A program is an ordered list of up to 30 workouts (an empty one shows "Add a workout"). It has no weekdays, no rest days and no start weekday.
- "Next" is the workout after the **last completed session from this program** on this phone, wrapping around at the end. It is the first workout when there is none.
- Nothing about done or missed is stored or shown. The "missed day" marks, the weekday status pills and the "Start for <weekday>" actions are removed.
- **A workout appears once per routine.** Repeats are dropped in conversion, keeping the first occurrence: A, B, A becomes A, B (which alternates A, B, A, B over time, the intent of the original week), and the 6-day Push Pull Legs becomes Push, Pull, Legs. 8 of the 17 catalogue programs repeat a template and are affected. Their `daysPerWeek` advice keeps the original training frequency. Claude's call: with a rotation, a repeated entry would make Next ambiguous and A, B, A would put A twice in a row at the wrap.
- Your place in the routine is **not backed up**. Backing it up would make every finished workout a program edit and set off edit-conflict copies across phones. On a new phone, Next starts at the first workout. This is Claude's call, accepted by Adi. Restored workouts do not help: the completed-workout backup payload carries no program UUID, and adding one is out of scope.
- `daysPerWeek` in the catalogue becomes advice text only, e.g. "3 workouts, about 3 days a week".

**ObjectBox (phone).**
- Programs keep their UUIDs. Each program's non-rest days become routine entries in their current day order, with repeats dropped (first occurrence kept). Rest slots are dropped, and so are `firstDayWeekday` and `activatedLocalDate`'s role in missed days.
- Follow `docs/OBJECTBOX.md`: stable UIDs, generated code committed, and a migration test from an old database with rest days, an all-rest program and an archived program.
- `WorkoutSessionEntity.programDayLocalDate` is no longer needed to work out done/missed. Keep `programUuid`, which drives Next. The builder decides whether to keep the date field for history.

**Backup (Supabase), new ADR-0019** (amends ADR-0017):
- Program payload v2: an ordered `order` list of workout UUIDs (0 to 30, unique, listing exactly the UUIDs in `workouts`; empty only for an empty program) replaces the 7-entry `days` array and `first_day_weekday`. Workouts, exercise snapshots, revision compare-and-set, op-UUID replay, tombstones, the restore feed and the 512 KiB cap are unchanged.
- The migration converts every stored v1 row to v2 (non-rest days in order, repeats dropped). An all-rest v1 program becomes an empty routine, which the phone shows as "Add a workout".
- After the migration, the server rejects v1 writes with a clear version error. This is Claude's call: there are no real users yet, and old TestFlight builds will show a sync error until updated.
- Contract `contracts/program_backup/v2/` gets fixtures (minimal, full, 30 workouts) and invalid fixtures (31 entries, duplicate, unknown UUID, a workout missing from `order`). It gets pgTAP tests, Python contract tests and Dart payload tests.
- Deployment order: the migration goes out through the manual `supabase-database` Codemagic job **before** any app build that sends v2.

**Catalogue.**
- The program schema replaces `week` (7 entries) with `workouts` (an ordered list of template ids), plus `daysPerWeek` as advice.
- The validator, the 17 programs and the phone parser are updated, and the change is published as the next catalogue release through the usual Codemagic job.
- Existing catalogue programs are converted mechanically: the non-null days in order, repeats dropped. The phone parser accepts both the old and new shapes during the changeover, so builds from before stage 4 keep working.

**Watch (Apple Watch and Wear OS).**
- No wire change. The phone sends the **Next** workout as `today`, with `local_date` set to today's date, and keeps accepting `program_day` echoes from finished watch workouts.
- Watch labels that say "today's program workout" become "Next".

**Consumers to update.** Today card, Train, my_program_page (replaced by the builder in section 4), the program detail "add this program" flow (no weekday question), the different-workout sheet (removed), start-program-day checks (no weekday or missed check, just "is this workout in the program"), watch snapshots, and "Better fit today" (ranks the program's workouts, no weekday gating).

### 4. One-screen program builder

```
New program                                   [Save]
  Name  [Push Pull Legs              ]
  ── 1  Pull Workout          ✎  ⋯ ──────────────
   Pull-up        3 × 8–10   rest 2:00   ⋯
   Barbell row    3 × 8      rest 1:40   ⋯
   [+ Add exercises]
  ── 2  Legs                  ✎  ⋯ ──────────────
   [+ Add exercises]
  [+ Add workout]   [Use a ready-made workout]
```

- The same screen is used for **New** and **Edit**. Edit is reached from the Edit link on Train.
- Workouts are reordered with drag handles. The ⋯ on a workout offers Rename, Duplicate and Remove.
- "Add exercises" opens the exercise library as a **multi-select** picker (search, filters, tick several, Add N). Picked exercises arrive with catalogue defaults (sets, rep range, rest).
- Sets, reps and rest are edited **in the row**: tapping the value opens a small inline editor or kit sheet with steppers, not today's Targets dialog with typed fields. The coaching note moves to the exercise's ⋯.
- "Use a ready-made workout" copies a catalogue template in as the next workout.
- Description, "make active" and start day are gone from the form. Description is optional under ⋯. A new program becomes active automatically when there is none, and otherwise a single "Make active" action shows on the program.
- Save writes the program and its outbox entry atomically, as today. Leaving with unsaved changes asks once.
- Adding a catalogue program copies it as-is (as today) and drops the weekday question.
- Old standalone plans stay reachable only through "Use a ready-made workout → My saved workouts", as today's "Copy one of my saved workouts".

### 5. The logger

```
←  Pull Workout          12:34     ⋯   [Finish]
  Pull-up                                    ⋯
   SET  PREVIOUS   KG    REPS   ✓
   1    60 × 8     [  ]  [  ]   ☐
   + Add set
  Barbell row                                ⋯
  …
  [+ Add exercise]
 ─────────────────────────────────────────────
  Rest 1:24     [−15]  [+15]  [Skip]
```

- The top bar holds back, the workout name, elapsed time, ⋯ (Pause, Open on Apple Watch when a watch is paired, Discard workout) and **Finish**.
- Removed from the top: "RECORDING LOCALLY · NO CONNECTION NEEDED", the "N completed of M sets" line, the big Pause/Finish/delete row, the Open on Apple Watch button and the Rest timer card with 60/90/120 chips.
- Each exercise header is the name, a muted equipment line and one ⋯ menu: **Swap** (#122), Rest time, Note and Remove. The per-card "Rest: 90s" chip and the 0/N pill go.
- The rest bar appears at the bottom when a set is ticked and counts down that exercise's rest. It has −15 / +15 / Skip and fires the existing haptic or notification. With no rest set, the bar does not appear.
- The bottom stale copy "Saved sets survive app restarts. Cloud backup is not enabled in this phase." is removed.
- Validation messages name only the fields on screen. "Enter valid reps, weight and RPE" becomes field-specific.
- Activity sessions (walk, run, ride) get the same top bar and lose their status line too.
- Durable writes, the outbox, the watch session_state and session_command behaviour are unchanged. This is a layout change only.

### 6. Style rules (apply everywhere)

- **One accent job.** Lime is for the single primary action on a screen, the Next marker and the selected tab. Text links and secondary buttons are neutral.
- **No uppercase eyebrows** on page headers or cards ("PROGRAMS AND WORKOUTS", "ENERGY NOW", "TODAY · PUSH PULL LEGS"). Sentence-case titles only.
- **Pills only for state that matters** (Next, Active). No "Upcoming/Rest/Today" pills, and no "Day N" subtitles.
- **Info (i) icons** only on the Health page and its detail pages, not on Today tiles or start cards.
- **Readable sizes.** Body text at least 15, secondary text at least 13 at 1× scale, and muted grey only for secondary facts. Check contrast in light and dark.
- **Numbers as label-over-value rows** (Volume, Time, Sets) wherever several stats sit together.
- **Plain words.** No "locally", "phase", "calibrated", "connection needed". The energy line reads e.g. "Energy 74 · Good to train", and "still learning" shows once on the Health page as "Gets more accurate after 20 workouts".
- Changes go into `apps/mobile/lib/core/design/` first (theme tokens and components), then the features use them. `docs/DESIGN_SYSTEM.md` is updated. The original `prototypes/performance-v2/` is not modified. The design system doc records that this redesign supersedes it where they differ.

## Stages

Each stage is independently shippable and reviewed.

1. **Calm and copy.** Style rules (section 6) in the kit, stale and engineering copy fixed, the energy card removed from Train and the start card, the start card's text links removed.
2. **Logger.** Section 5. Coordinate with #122's swap (see below).
3. **Routine model: server and contracts.** ADR-0019, payload v2 contract and fixtures, migration with pgTAP, catalogue schema, validator and content, catalogue release. Adi runs the `supabase-database` job before stage 4 ships.
4. **Routine model and builder: app.** ObjectBox migration, outbox/restore/export v2, Next logic, watch snapshot as Next, removal of weekday UI and the different-workout sheet, and the one-screen builder (section 4) replacing `my_program_page`, so a stage-4 build always has a way to edit programs. This is the biggest stage and may ship as two PRs merged together.
5. **Navigation.** Three tabs with Health folded into Today, Train as a routine list (section 2) and the no-program onboarding card.

## Coordination with the #122-#126 thread

- **#122 (swap):** its design puts a swap icon on each logger exercise header and each editor row. This redesign puts **Swap inside the exercise ⋯ menu** in both the logger and the builder. The equipment-chip sheet and the "Just today / Update <workout>" Finish sheet are unaffected. If #122 ships first, stage 2 moves the icon into the menu.
- **#123 (build-a-workout):** adds a Train entry point. It must fit section 2 as a secondary row item, and it should share the multi-select picker from section 4.
- **#125 (Progress heatmap):** Progress is untouched here, so there is no conflict.
- **#124 and #126:** no overlap expected.

## Left to the builder

- Exact type scale and spacing tokens within the section 6 rules, the inline set/rep editor widget, and the drag-reorder widget. Use or extend the kit.
- Whether `programDayLocalDate` is kept on sessions for history.
- Catalogue release numbering and the phone parser's handling of the schema bump.
- Test strategy per stage, following AGENTS.md (format, analyze, test, contract tests, pgTAP on CI).
