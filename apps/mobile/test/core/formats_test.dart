import 'package:beyondrep/core/formats.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 12, 1);

  group('formatDayLabel', () {
    test('today and yesterday', () {
      expect(
        formatDayLabel(DateTime(2026, 12, 1, 23, 59), today: today),
        'Today',
      );
      expect(formatDayLabel(DateTime(2026, 11, 30), today: today), 'Yesterday');
    });

    test('weekday, day and month; year only when not the current year', () {
      expect(
        formatDayLabel(DateTime(2026, 11, 24), today: today),
        'Tue 24 Nov',
      );
      expect(
        formatDayLabel(DateTime(2025, 12, 31), today: today),
        'Wed 31 Dec 2025',
      );
    });

    test('yesterday across a month and year boundary', () {
      expect(
        formatDayLabel(DateTime(2025, 12, 31), today: DateTime(2026, 1, 1)),
        'Yesterday',
      );
    });
  });

  group('formatTimeOfDay', () {
    test('24-hour and 12-hour', () {
      expect(
        formatTimeOfDay(DateTime(2026, 1, 1, 18, 5), use24h: true),
        '18:05',
      );
      expect(
        formatTimeOfDay(DateTime(2026, 1, 1, 18, 5), use24h: false),
        '6:05 PM',
      );
      expect(
        formatTimeOfDay(DateTime(2026, 1, 1, 0, 7), use24h: true),
        '00:07',
      );
      expect(
        formatTimeOfDay(DateTime(2026, 1, 1, 0, 7), use24h: false),
        '12:07 AM',
      );
      expect(
        formatTimeOfDay(DateTime(2026, 1, 1, 12, 0), use24h: false),
        '12:00 PM',
      );
    });
  });

  test('formatElapsedClock', () {
    expect(formatElapsedClock(const Duration(seconds: 42)), '0:42');
    expect(formatElapsedClock(const Duration(hours: 2, seconds: 5)), '2:00:05');
    expect(
      formatElapsedClock(const Duration(minutes: 47, seconds: 12)),
      '47:12',
    );
    expect(
      formatElapsedClock(const Duration(hours: 1, minutes: 17, seconds: 32)),
      '1:17:32',
    );
  });

  test('formatTotalDuration', () {
    expect(formatTotalDuration(const Duration(minutes: 45)), '45m');
    expect(formatTotalDuration(const Duration(minutes: 63)), '1h 3m');
    expect(formatTotalDuration(const Duration(minutes: 75)), '1h 15m');
    expect(formatTotalDuration(const Duration(minutes: 120)), '2h');
    expect(formatTotalDuration(const Duration(seconds: 30)), '0m');
    expect(formatTotalDuration(Duration.zero), '0m');
    expect(formatTotalDuration(const Duration(minutes: 60)), '1h');
  });

  test('formatDistanceValue', () {
    expect(formatDistanceValue(5200), '5.20');
    expect(formatDistanceValue(999), '1.00');
  });

  group('timeZoneSuffix', () {
    test('same offset gives no suffix', () {
      expect(
        timeZoneSuffix(
          recordedOffset: const Duration(hours: 1),
          phoneOffsetAtThatTime: const Duration(hours: 1),
        ),
        isNull,
      );
    });

    test('a real zone change shows the recorded offset', () {
      expect(
        timeZoneSuffix(
          recordedOffset: const Duration(hours: 1),
          phoneOffsetAtThatTime: Duration.zero,
        ),
        '(UTC+01:00)',
      );
      expect(
        timeZoneSuffix(
          recordedOffset: Duration.zero,
          phoneOffsetAtThatTime: const Duration(hours: 1),
        ),
        '(UTC+00:00)',
      );
    });

    test('half-hour and negative offsets', () {
      expect(
        timeZoneSuffix(
          recordedOffset: const Duration(hours: 5, minutes: 30),
          phoneOffsetAtThatTime: Duration.zero,
        ),
        '(UTC+05:30)',
      );
      expect(
        timeZoneSuffix(
          recordedOffset: const Duration(hours: -8),
          phoneOffsetAtThatTime: Duration.zero,
        ),
        '(UTC-08:00)',
      );
      expect(
        timeZoneSuffix(
          recordedOffset: const Duration(hours: -3, minutes: -30),
          phoneOffsetAtThatTime: Duration.zero,
        ),
        '(UTC-03:30)',
      );
    });
  });
}
