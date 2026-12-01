import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/training_preferences.dart';

/// Stars or unstars one exercise. Local to this phone; never synced.
class FavouriteStar extends ConsumerWidget {
  const FavouriteStar({required this.exerciseId, super.key});

  final String exerciseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final starred = ref.watch(
      favouriteExercisesProvider.select((ids) => ids.contains(exerciseId)),
    );
    return IconButton(
      tooltip: starred ? 'Remove from favourites' : 'Add to favourites',
      icon: Icon(starred ? Icons.star : Icons.star_border),
      color: starred ? Theme.of(context).colorScheme.primary : null,
      onPressed: () =>
          ref.read(favouriteExercisesProvider.notifier).toggle(exerciseId),
    );
  }
}

/// The empty state of the Favourites filter.
const noFavouritesCopy =
    'No favourites yet. Tap the star on an exercise to add it.';
