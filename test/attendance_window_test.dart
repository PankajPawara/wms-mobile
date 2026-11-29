import 'package:flutter_test/flutter_test.dart';
import 'package:wms_mobile/features/attendance/screens/attendance_calendar_screen.dart';

void main() {
  group('Personal Attendance 7-day self-edit window', () {
    final anchorNow = DateTime(2026, 11, 28, 14, 30);

    test('allows same day edits', () {
      expect(
        AttendanceCalendarScreen.isDateEditable(DateTime(2026, 11, 28), now: anchorNow),
        isTrue,
      );
    });

    test('allows edits up to 7 days in the past (inclusive)', () {
      expect(
        AttendanceCalendarScreen.isDateEditable(DateTime(2026, 11, 21), now: anchorNow),
        isTrue,
      );
      expect(
        AttendanceCalendarScreen.isDateEditable(DateTime(2026, 11, 24), now: anchorNow),
        isTrue,
      );
    });

    test('locks dates older than 7 days and future dates', () {
      expect(
        AttendanceCalendarScreen.isDateEditable(DateTime(2026, 11, 20), now: anchorNow),
        isFalse,
      );
      expect(
        AttendanceCalendarScreen.isDateEditable(DateTime(2026, 11, 29), now: anchorNow),
        isFalse,
      );
    });
  });
}
