# Exercise card header (2026-12-11)

Owner's report: on the active workout screen the exercise picture, name and equipment line "do not look good together".

## Cause

`_ExerciseCard` in `active_workout_page.dart` builds the header by hand:

- the 52 dp thumbnail sits at `top: 4` (spans 4 to 56 dp);
- the text column sits at `top: 8`, and `ExerciseNameLink` wraps the name in a 48 dp minimum-height box with the text centred in it (8 to 56 dp);
- the equipment line comes after that box, so it starts at about 56 dp, below the picture's bottom edge.

So the name floats in the middle of the picture and the equipment hangs underneath it. The finished-workout card (`workout_history_detail_page.dart`) repeats the same structure at 44 dp. The library list (`NsListCard`) gets it right: a centred row, title, 3 dp gap, muted subtitle.

The equipment line also shows the catalogue's catch-all `other` tag ("Bodyweight, Other"), which tells the reader nothing once the exercise is under way. Where people choose exercises it stays: `docs/CATALOG.md` (Equipment) lists `other` on purpose so the filter never implies a plain barbell or dumbbell is enough.

## Change

Data owner: display only, no stored data changes (`equipmentSnapshot`, the catalogue and the local exercise rows keep their values).

1. `visibleEquipment(String label)` in `features/catalog/domain/exercise_choices.dart`, for the workout card header only: drops the `Other` entry, in any case, from a stored equipment label ("Bodyweight, Other" to "Bodyweight", "Other" to ""). Display only: `equipmentSnapshot` and `exerciseRequiresExternalLoad` keep the stored value.
2. `ExerciseHeader` in `features/train/exercise_name_link.dart`: thumbnail, then a text column (name, `titleMedium`; equipment, muted `bodySmall`, 2 dp below; both wrap in full, never cut) vertically centred on the thumbnail, then an optional `trailing` widget. With a `definitionUuid`, the picture and text are one tap target (ink with a 12 dp radius, at least 48 dp tall) with one semantics node: button, label `Open <name>`, value the visible equipment. Without one it is plain and not a button.
3. Use `ExerciseHeader` in `_ExerciseCard` (52 dp, trailing `NsMoreButton`) and in the finished-workout exercise card (44 dp). `ExerciseNameLink` and `ExerciseThumbnailLink` have no other caller, so they are deleted.
4. The library row, picker, equipment filter and exercise page keep `Other`; `docs/CATALOG.md` says the header leaves it out and why.

Out of scope: the pictures themselves (ADR-0025, Free Exercise DB photographs); replacing or restyling them is the owner's call.

## Tests first

- `visibleEquipment`: drops Other in any position and any case, keeps order, empty for Other alone, unchanged otherwise.
- `ExerciseHeader` widget: text block centred on the thumbnail (within 1 dp) and the equipment line ends above the thumbnail's bottom edge; Other hidden; no equipment line when empty; tapping picture, name or equipment opens `/train/exercises/<id>`; one semantics node `Open <name>`; at least 48 dp tall with a 44 dp picture and no equipment; at 320 dp and text scale 2 a long name and equipment wrap with no overflow and no paragraph exceeding its lines; no uuid means no button.
- Library row still reads "Chest · Bodyweight, Other" (`test/train/exercise_catalog_equipment_test.dart`).
- Active workout and finished-workout cards render an `ExerciseHeader`; existing `Open <name>` tests keep passing.

Checks: `dart format`, `flutter analyze`, `flutter test`.
