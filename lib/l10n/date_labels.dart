import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import 'app_localizations.dart';

const _enMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _enWeekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

const _zhWeekdays = ['一', '二', '三', '四', '五', '六', '日'];

/// 月份 key（YYYY-MM）→ 中文 `2026年12月` / 英文 `Dec 2026`。
String monthKeyLabel(BuildContext context, String monthKey) {
  final parts = monthKey.split('-');
  if (parts.length != 2) return monthKey;
  final m = int.tryParse(parts[1]);
  if (m == null || m < 1 || m > 12) return monthKey;
  if (context.l10n.isEnglish) return '${_enMonths[m - 1]} ${parts[0]}';
  return '${parts[0]}年$m月';
}

/// 年份 → 中文 `2026年` / 英文 `2026`。
String yearLabel(BuildContext context, int year) =>
    context.l10n.isEnglish ? '$year' : '$year年';

/// 日期分组头：中文 `12月06日 周六` / 英文 `Dec 6, Sat`。
String dateGroupLabel(BuildContext context, String date) {
  final d = tryParseIsoDate(date);
  if (d == null) return date;
  if (context.l10n.isEnglish) {
    return '${_enMonths[d.month - 1]} ${d.day}, ${_enWeekdays[d.weekday - 1]}';
  }
  final md =
      '${d.month.toString().padLeft(2, '0')}月'
      '${d.day.toString().padLeft(2, '0')}日';
  return '$md 周${_zhWeekdays[d.weekday - 1]}';
}
