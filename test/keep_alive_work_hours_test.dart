import 'package:flutter_test/flutter_test.dart';
import 'package:wms_mobile/core/services/keep_alive_service.dart';

void main() {
  group('KeepAliveService work-hours window (08:30 - 21:30 IST Mon-Sat)', () {
    DateTime utcForIst(int year, int month, int day, int istHour, int istMin) {
      return DateTime.utc(year, month, day, istHour, istMin)
          .subtract(const Duration(hours: 5, minutes: 30));
    }

    test('returns true at exact start & end boundaries on Mon-Sat', () {
      // Saturday 2026-11-28
      expect(KeepAliveService.isWithinWorkHours(utcForIst(2026, 11, 28, 8, 30)), isTrue);
      expect(KeepAliveService.isWithinWorkHours(utcForIst(2026, 11, 28, 14, 15)), isTrue);
      expect(KeepAliveService.isWithinWorkHours(utcForIst(2026, 11, 28, 21, 30)), isTrue);
    });

    test('returns false before 08:30 IST and after 21:30 IST', () {
      expect(KeepAliveService.isWithinWorkHours(utcForIst(2026, 11, 28, 8, 29)), isFalse);
      expect(KeepAliveService.isWithinWorkHours(utcForIst(2026, 11, 28, 21, 31)), isFalse);
      expect(KeepAliveService.isWithinWorkHours(utcForIst(2026, 11, 28, 3, 0)), isFalse);
    });

    test('returns false all day Sunday', () {
      // Sunday 2026-11-29
      expect(KeepAliveService.isWithinWorkHours(utcForIst(2026, 11, 29, 12, 0)), isFalse);
      expect(KeepAliveService.isWithinWorkHours(utcForIst(2026, 11, 29, 9, 0)), isFalse);
    });
  });
}
