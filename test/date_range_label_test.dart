import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/l10n/app_localizations.dart';
import 'package:master_bean/l10n/date_labels.dart';
import 'package:master_bean/ui/widgets/date_range_label.dart';

void main() {
  test('isoDateOf 补零到 YYYY-MM-DD', () {
    expect(isoDateOf(DateTime(2026, 1, 2)), '2026-01-02');
    expect(isoDateOf(DateTime(2024, 2, 29)), '2024-02-29');
  });

  test('fullMonthKeyOf 仅识别完整自然月', () {
    expect(
      fullMonthKeyOf(DateTime(2026, 12, 1), DateTime(2026, 12, 31)),
      '2026-12',
    );
    expect(
      fullMonthKeyOf(DateTime(2024, 2, 1), DateTime(2024, 2, 29)),
      '2024-02',
    );
    expect(
      fullMonthKeyOf(DateTime(2025, 2, 1), DateTime(2025, 2, 28)),
      '2025-02',
    );
    expect(
      fullMonthKeyOf(DateTime(2025, 2, 1), DateTime(2025, 2, 27)),
      isNull,
    );
    expect(
      fullMonthKeyOf(DateTime(2026, 1, 2), DateTime(2026, 1, 31)),
      isNull,
    );
    expect(
      fullMonthKeyOf(DateTime(2026, 1, 1), DateTime(2026, 2, 28)),
      isNull,
    );
    expect(fullMonthKeyOf(null, DateTime(2026, 1, 31)), isNull);
    expect(fullMonthKeyOf(DateTime(2026, 1, 1), null), isNull);
    expect(fullMonthKeyOf(null, null), isNull);
  });

  testWidgets('日期范围标签支持中英文、整月、整年与自定义范围', (tester) async {
    final labels = <String>[];
    Future<void> pump(Locale locale) async {
      labels.clear();
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              labels.addAll([
                formatDateRangeLabel(
                  context,
                  DateTime(2026, 12, 1),
                  DateTime(2026, 12, 31),
                ),
                formatDateRangeLabel(
                  context,
                  DateTime(2026, 1, 1),
                  DateTime(2026, 12, 31),
                ),
                formatDateRangeLabel(
                  context,
                  DateTime(2026, 3, 5),
                  DateTime(2026, 3, 5),
                ),
                formatDateRangeLabel(
                  context,
                  DateTime(2026, 3, 5),
                  DateTime(2026, 3, 8),
                ),
                formatDateRangeLabel(context, null, null),
              ]);
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pump(const Locale('zh'));
    expect(labels, ['2026年12月', '2026年', '2026-03-05', '2026-03-05 ~ 2026-03-08', '全部时间']);

    await pump(const Locale('en'));
    expect(labels, ['Dec 2026', '2026', '2026-03-05', '2026-03-05 ~ 2026-03-08', 'All time']);
  });

  testWidgets('月份、年份与日期分组标签中英文及非法日期回退', (tester) async {
    final values = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            values.addAll([
              monthKeyLabel(context, '2026-12'),
              monthKeyLabel(context, 'bad-key'),
              monthKeyLabel(context, '2026-13'),
              yearLabel(context, 2026),
              dateGroupLabel(context, '2026-12-05'),
              dateGroupLabel(context, '2026-02-30'),
            ]);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(values, [
      '2026年12月',
      'bad-key',
      '2026-13',
      '2026年',
      '12月05日 周六',
      '2026-02-30',
    ]);
  });
}
