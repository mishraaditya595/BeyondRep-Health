import '../../workouts/domain/workout_models.dart';

/// Input modes the watches cannot log yet: `watch_link/v1` kinds are `reps`
/// and `duration` only, and the watch decoders reject anything else. Loaded
/// holds (`duration_load`) and carries, sleds and sprints (`distance_load`)
/// stay on the phone (docs/superpowers/specs/
/// 2026-12-14-carry-sled-sprint-logging-design.md, section 4).
const phoneOnlyInputModes = {'duration_load', 'distance_load'};

/// Whether an exercise is left off the watch link: by its definition's
/// [mode], or without a definition on this device by its [sets]: any
/// distance, or a time with a load.
bool isLeftOffWatch(String? mode, Iterable<WorkoutSetRecord> sets) =>
    mode != null
    ? phoneOnlyInputModes.contains(mode)
    : sets.any(
        (s) =>
            s.distanceMeters != null ||
            (s.durationSeconds != null && (s.loadGrams ?? 0) > 0),
      );
