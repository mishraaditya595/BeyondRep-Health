import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../programs/application/program_providers.dart';
import '../programs/domain/program_models.dart';
import '../workouts/data/objectbox_workout_library_repository.dart';

/// One workout of the active routine as Train and Today show it.
class RoutineCardData {
  const RoutineCardData({
    required this.planUuid,
    required this.name,
    required this.preview,
    required this.exerciseCount,
    required this.isNext,
  });

  final String planUuid;
  final String name;

  /// Exercise names in position order, joined with ", ".
  final String preview;
  final int exerciseCount;
  final bool isNext;
}

/// "1 exercise" or "<n> exercises".
String routineCountLabel(int n) => n == 1 ? '1 exercise' : '$n exercises';

/// The active program and a card per workout in routine order, computed
/// fresh. Null without an active program or when the store cannot be read.
/// Refreshed by [invalidatePrograms] through [programRoutineProvider].
final routineCardsProvider =
    Provider.autoDispose<
      ({TrainingProgramRecord program, List<RoutineCardData> cards})?
    >((ref) {
      final routine = ref.watch(programRoutineProvider);
      if (routine == null) return null;
      Map<String, String> names;
      try {
        names = {
          for (final e
              in ref
                  .watch(workoutLibraryRepositoryProvider)
                  .listExercises(includeArchived: true))
            e.uuid: e.name,
        };
      } on Object {
        names = const {};
      }
      final cards = <RoutineCardData>[];
      for (final plan in routine.plans) {
        final ordered = [...plan.exercises]
          ..sort((a, b) => a.position.compareTo(b.position));
        final known = [
          for (final row in ordered)
            if (names[row.exerciseUuid] != null) names[row.exerciseUuid]!,
        ];
        cards.add(
          RoutineCardData(
            planUuid: plan.uuid,
            name: plan.name,
            preview: known.join(', '),
            exerciseCount: known.length,
            isNext: plan.uuid == routine.nextPlanUuid,
          ),
        );
      }
      return (program: routine.program, cards: cards);
    });
