import '../../watch/widgets/live_watch_workout_card.dart';

/// The only URL prefix a widget tap may use. Matched case-sensitively on the
/// raw link text: `Uri.parse` lowercases the scheme and host and removes dot
/// segments, so a parsed `Uri` cannot tell an allowed link from a look-alike.
const _prefix = 'beyondrep://open/';

final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

const _fallback = '/today';

/// Maps a `beyondrep://open/...` link to a go_router location.
///
/// Matching is exact against the raw text: no percent-decoding, no dot
/// segment resolution, no case folding. Anything not allowed opens `/today`.
String widgetRouteFor(
  String link, {
  required String? nextPlanUuid,
  required bool hasPhoneSession,
  required bool hasWatchSession,
}) {
  if (!link.startsWith(_prefix)) return _fallback;
  final rest = link.substring(_prefix.length);
  if (rest.contains('#')) return _fallback;

  final queryStart = rest.indexOf('?');
  final path = queryStart < 0 ? rest : rest.substring(0, queryStart);
  final query = queryStart < 0 ? null : rest.substring(queryStart + 1);

  if (path == 'workout/next') {
    return _nextWorkoutRoute(query, nextPlanUuid);
  }
  if (query != null) return _fallback;

  switch (path) {
    case 'today':
      return '/today';
    case 'train':
      return '/train';
    case 'workout/active':
      if (hasPhoneSession) return '/train/workout';
      if (hasWatchSession) return liveWatchWorkoutRoute;
      return '/train';
    case 'progress':
    case 'recovery':
      return '/progress';
    case 'health':
      return '/health';
    case 'health/energy':
      return '/health/readiness';
    case 'health/sleep':
      return '/health/sleep';
    case 'health/heart':
      return '/health/heart';
    case 'health/activity':
      return '/health/activity';
    case 'health/body':
      return '/health/body';
    default:
      return _fallback;
  }
}

/// `workout/next` takes exactly one query key, `id`, and nothing else.
String _nextWorkoutRoute(String? query, String? nextPlanUuid) {
  if (query == null) return '/train';
  final parts = query.split('&');
  if (parts.length != 1 || !parts.single.startsWith('id=')) return _fallback;

  final id = parts.single.substring('id='.length);
  if (!_uuid.hasMatch(id)) return _fallback;
  if (id == nextPlanUuid) return '/today';
  return '/train';
}
