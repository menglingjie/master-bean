import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  group('isValidIsoDate', () {
    test('接受格式正确的日期，包括闰年', () {
      expect(isValidIsoDate('2026-01-01'), isTrue);
      expect(isValidIsoDate('2026-12-31'), isTrue);
      expect(isValidIsoDate('2024-02-29'), isTrue);
      expect(isValidIsoDate('2000-02-29'), isTrue);
      expect(isValidIsoDate('2024-04-30'), isTrue);
    });

    test('拒绝格式错误', () {
      expect(isValidIsoDate(null), isFalse);
      expect(isValidIsoDate(''), isFalse);
      expect(isValidIsoDate('2026-1-01'), isFalse);
      expect(isValidIsoDate('2026-01-1'), isFalse);
      expect(isValidIsoDate('2026/01/01'), isFalse);
      expect(isValidIsoDate('01-01-2026'), isFalse);
      expect(isValidIsoDate('2026-01-01 00:00'), isFalse);
      expect(isValidIsoDate('2026-01-01T00:00:00'), isFalse);
      expect(isValidIsoDate('abc'), isFalse);
    });

    test('拒绝越界月份与日期', () {
      expect(isValidIsoDate('2026-00-10'), isFalse);
      expect(isValidIsoDate('2026-13-01'), isFalse);
      expect(isValidIsoDate('2026-01-00'), isFalse);
      expect(isValidIsoDate('2026-01-32'), isFalse);
      expect(isValidIsoDate('2026-04-31'), isFalse);
    });

    test('拒绝不存在的 2 月 29 日', () {
      expect(isValidIsoDate('2026-02-30'), isFalse);
      expect(isValidIsoDate('2023-02-29'), isFalse);
      expect(isValidIsoDate('2025-02-29'), isFalse);
    });

    test('tryParseIsoDate 对非法日期返回 null，不被归一化', () {
      expect(tryParseIsoDate('2026-02-30'), isNull);
      expect(tryParseIsoDate('2026-13-01'), isNull);
      expect(tryParseIsoDate('2026-00-10'), isNull);
      expect(tryParseIsoDate('2024-02-29'), DateTime(2024, 2, 29));
    });
  });
}
