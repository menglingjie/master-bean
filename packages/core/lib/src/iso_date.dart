/// ISO 日历日期（`YYYY-MM-DD`）严格校验。
///
/// 账本日期始终以定长字符串保存，避免时区影响；仅匹配格式还不够，
/// `2026-02-30` 会被 [DateTime.parse] 归一成 3 月 2 日，导致预览与入账
/// 日期不一致，因此必须同时校验真实日历日期。
final RegExp _isoDatePattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

const List<int> _daysInMonth = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];

bool _isLeapYear(int year) =>
    year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);

/// 是否为合法的公历 ISO 日期字符串（`YYYY-MM-DD`）。
///
/// 拒绝格式错误、月份 00/13、日期 00、`2026-02-30`、非闰年 `2023-02-29`
/// 等非法日期；`2024-02-29` 等合法闰年日期正常通过。年份限定为 0001-9999。
bool isValidIsoDate(String? value) {
  if (value == null) return false;
  final match = _isoDatePattern.firstMatch(value);
  if (match == null) return false;
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  if (year < 1 || month < 1 || month > 12) return false;
  final maxDay = month == 2 && _isLeapYear(year) ? 29 : _daysInMonth[month - 1];
  return day >= 1 && day <= maxDay;
}

/// 把合法的 ISO 日期字符串解析为 [DateTime]；非法日期返回 null。
///
/// 与 [DateTime.tryParse] 不同，非法日期不会被静默归一化。
DateTime? tryParseIsoDate(String? value) {
  if (!isValidIsoDate(value)) return null;
  final parts = value!.split('-');
  return DateTime(
    int.parse(parts[0]),
    int.parse(parts[1]),
    int.parse(parts[2]),
  );
}
