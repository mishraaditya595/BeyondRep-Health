import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../data/exercise_image_repository.dart';

/// The exercise drawings repository (ADR-0025), or null when the build has no
/// `SUPABASE_URL` (tests, local runs): every exercise then shows its fallback
/// tile.
final exerciseImageRepositoryProvider =
    FutureProvider<ExerciseImageRepository?>((ref) async {
      const url = String.fromEnvironment('SUPABASE_URL');
      if (url.isEmpty) return null;
      final base = await getApplicationCacheDirectory();
      final client = http.Client();
      ref.onDispose(client.close);
      return ExerciseImageRepository(
        client: client,
        cacheDir: Directory('${base.path}/exercise_images'),
        baseUrl: Uri.parse(url),
      );
    });

/// The cached frames of one exercise; empty when it has no drawing or it is
/// unavailable. Auto-disposed so a later visit retries after the back-off.
final exerciseImageFramesProvider = FutureProvider.autoDispose
    .family<List<File>, String>((ref, exerciseId) async {
      final repository = await ref.watch(
        exerciseImageRepositoryProvider.future,
      );
      if (repository == null) return const [];
      return repository.frames(exerciseId);
    });

/// Starts downloading the drawings of [exerciseIds] in the background, so they
/// are cached before the user is offline. Never throws.
Future<void> prefetchExerciseImages(
  Future<ExerciseImageRepository?> repository,
  Iterable<String> exerciseIds,
) async {
  try {
    await (await repository)?.prefetch(exerciseIds);
  } on Object {
    // Best effort.
  }
}
