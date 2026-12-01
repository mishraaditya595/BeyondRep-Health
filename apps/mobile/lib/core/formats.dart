import 'date_labels.dart';

/// "Today", "Yesterday", "Tue 24 Nov", or "Tue 24 Nov 2025" when the year is
/// not [today]'s. Only the calendar day of [local] and [today] is used.
String formatDayLabel(DateTime local, {required DateTime today}) {
  final day = DateTime.utc(local.year, local.month, local.day);
  final now = DateTime.utc(today.year, today.month, today.day);
  final ago = now.difference(day).inDays;
  if (ago == 0) return 'Today';
  if (ago == 1) return 'Yesterday';
  final base = '${weekdayName(day).substring(0, 3)} ${shortDateLabel(day)}';
  return day.year == now.year ? base : '$base ${day.year}';
}

/// "18:05" or "6:05 PM".
String formatTimeOfDay(DateTime local, {required bool use24h}) {
  final minute = local.minute.toString().padLeft(2, '0');
  if (use24h) return '${local.hour.toString().padLeft(2, '0')}:$minute';
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  return '$hour:$minute ${local.hour < 12 ? 'AM' : 'PM'}';
}

/// "(UTC+05:30)" when a time was recorded in [recordedOffset] but the phone's
/// offset at that same instant is different, else null. Compare against the
/// phone's offset at that instant, not now, so daylight saving alone never
/// adds a suffix.
String? timeZoneSuffix({
  required Duration recordedOffset,
  required Duration phoneOffsetAtThatTime,
}) {
  if (recordedOffset == phoneOffsetAtThatTime) return null;
  final minutes = recordedOffset.inMinutes;
  final hh = (minutes.abs() ~/ 60).toString().padLeft(2, '0');
  final mm = (minutes.abs() % 60).toString().padLeft(2, '0');
  return '(UTC${minutes >= 0 ? '+' : '-'}$hh:$mm)';
}

/// One session's elapsed time: "0:42", "47:12", "1:17:32".
String formatElapsedClock(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final seconds = two(d.inSeconds % 60);
  return d.inHours > 0
      ? '${d.inHours}:${two(d.inMinutes % 60)}:$seconds'
      : '${d.inMinutes}:$seconds';
}

/// Totals and sleep: "45m", "1h 3m", "1h 15m", "2h". Seconds are dropped, so
/// under a minute reads "0m".
String formatTotalDuration(Duration d) {
  final minutes = d.inMinutes;
  if (minutes < 60) return '${minutes}m';
  final rest = minutes % 60;
  return rest == 0 ? '${minutes ~/ 60}h' : '${minutes ~/ 60}h ${rest}m';
}

/// Kilometres to two places without the unit: "5.20".
String formatDistanceValue(int meters) => (meters / 1000).toStringAsFixed(2);
