import 'package:mealpal_ph/mealpal_ph.dart';
import 'package:test/test.dart';

void main() {
  test('a day this year needs no year', () {
    final now = DateTime(2026, 12, 28);
    expect(formatDay(DateTime(2026, 12, 27), now: now), '27 Dec');
    expect(formatDay(DateTime(2026, 1, 3), now: now), '3 Jan');
    expect(formatDay(DateTime(2025, 12, 27), now: now), '27 Dec 2025');
  });

  test('a time is on the 12 hour clock', () {
    expect(formatTime(DateTime(2026, 1, 1, 0, 5)), '12:05 AM');
    expect(formatTime(DateTime(2026, 1, 1, 9, 30)), '9:30 AM');
    expect(formatTime(DateTime(2026, 1, 1, 12)), '12:00 PM');
    expect(formatTime(DateTime(2026, 1, 1, 16, 5)), '4:05 PM');
  });
}
