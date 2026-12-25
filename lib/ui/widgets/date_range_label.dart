import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/date_labels.dart';

/// 日期 → YYYY-MM-DD（账本日期同为定长 ISO 字符串，可直接字典序比较）。
String isoDateOf(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// 若 [from]/[to]（闭区间）恰好覆盖一个自然月，返回月份 key（YYYY-MM），
/// 否则返回 null。用于把报表时间范围映射到交易页的月份筛选。
String? fullMonthKeyOf(DateTime? from, DateTime? to) {
  if (from == null || to == null) return null;
  final lastDay = DateUtils.getDaysInMonth(to.year, to.month);
  if (from.year == to.year &&
      from.month == to.month &&
      from.day == 1 &&
      to.day == lastDay) {
    return '${from.year.toString().padLeft(4, '0')}-'
        '${from.month.toString().padLeft(2, '0')}';
  }
  return null;
}

/// 范围标签：整月 → `2026年12月` / `Dec 2026`；整年 → `2026年` / `2026`；
/// 其余 → `起 ~ 止`（同日只显示一天）；无范围 → `全部时间`。
String formatDateRangeLabel(
  BuildContext context,
  DateTime? from,
  DateTime? to,
) {
  if (from == null || to == null) return context.tr('全部时间');
  final monthKey = fullMonthKeyOf(from, to);
  if (monthKey != null) return monthKeyLabel(context, monthKey);
  final fullYear =
      from.day == 1 &&
      from.month == 1 &&
      to.day == 31 &&
      to.month == 12 &&
      from.year == to.year;
  if (fullYear) return yearLabel(context, from.year);
  final f = isoDateOf(from);
  final t = isoDateOf(to);
  return f == t ? f : '$f ~ $t';
}
