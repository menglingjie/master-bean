import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  group('LedgerController 交易列表排序', () {
    test('按交易日期倒序，补记历史日期不会排到最前面', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-06-10 * "较早记录"\n'
          '  Expenses:Food  10 CNY\n'
          '  Assets:Cash  -10 CNY\n'
          '2026-06-12 * "较晚记录"\n'
          '  Expenses:Food  20 CNY\n'
          '  Assets:Cash  -20 CNY\n',
        ),
      );
      // 模拟「今天补记几天前的账」：追加到文件末尾。
      controller.doc.appendTransaction(
        Transaction(
          date: '2026-06-08',
          narration: '补记',
          postings: [
            Posting('Expenses:Food', Amount(Decimal.parse('5'), 'CNY')),
            Posting('Assets:Cash', Amount(Decimal.parse('-5'), 'CNY')),
          ],
        ),
      );

      expect(
        controller.transactions.map((e) => e.txn.date),
        ['2026-06-12', '2026-06-10', '2026-06-08'],
      );
    });

    test('排序缓存随文档变更失效', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-06-10 * "较早记录"\n'
          '  Expenses:Food  10 CNY\n'
          '  Assets:Cash  -10 CNY\n'
          '2026-06-12 * "较晚记录"\n'
          '  Expenses:Food  20 CNY\n'
          '  Assets:Cash  -20 CNY\n',
        ),
      );
      expect(controller.transactions.map((e) => e.txn.date), [
        '2026-06-12',
        '2026-06-10',
      ]);

      controller.doc.appendTransaction(
        Transaction(
          date: '2026-06-11',
          narration: '新记录',
          postings: [
            Posting('Expenses:Food', Amount(Decimal.parse('5'), 'CNY')),
            Posting('Assets:Cash', Amount(Decimal.parse('-5'), 'CNY')),
          ],
        ),
      );

      expect(controller.transactions.map((e) => e.txn.date), [
        '2026-06-12',
        '2026-06-11',
        '2026-06-10',
      ]);
    });

    test('先过滤再排序：命中结果按日期倒序且同日顺序不变', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-05-01 * "五月"\n'
          '  Expenses:Food  10 CNY\n'
          '  Assets:Cash  -10 CNY\n'
          '2026-06-10 * "六月先录入"\n'
          '  Expenses:Food  20 CNY\n'
          '  Assets:Cash  -20 CNY\n'
          '2026-06-12 * "六月后录入"\n'
          '  Expenses:Food  30 CNY\n'
          '  Assets:Cash  -30 CNY\n',
        ),
      );

      expect(
        controller
            .transactionsWhere((e) => e.txn.date.startsWith('2026-06'))
            .map((e) => e.txn.narration),
        ['六月后录入', '六月先录入'],
      );
      expect(controller.hasTransactions, isTrue);
    });

    test('同一天的交易保持后录入的在前', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-06-10 * "先录入"\n'
          '  Expenses:Food  10 CNY\n'
          '  Assets:Cash  -10 CNY\n'
          '2026-06-10 * "后录入"\n'
          '  Expenses:Food  20 CNY\n'
          '  Assets:Cash  -20 CNY\n',
        ),
      );

      expect(
        controller.transactions.map((e) => e.txn.narration),
        ['后录入', '先录入'],
      );
    });
  });

  group('LedgerController SAF 状态', () {
    final uri = Uri.parse(
      'content://com.android.externalstorage.documents/document/primary%3Ame.bean',
    );

    test('从 content URI 打开时记录目标与显示名', () {
      final controller = LedgerController();
      controller.openText(
        '2026-01-01 open Assets:Cash CNY\n',
        null,
        uri: uri,
        name: 'me.bean',
      );

      expect(controller.filePath, isNull);
      expect(controller.contentUri, uri);
      expect(controller.displayName, 'me.bean');
      expect(controller.dirty, isFalse);
    });

    test('打开本地文件会清空上一次的 SAF 目标', () {
      final controller = LedgerController();
      controller.openText('', null, uri: uri, name: 'me.bean');
      controller.openText('', '/tmp/main.bean');

      expect(controller.filePath, '/tmp/main.bean');
      expect(controller.contentUri, isNull);
      expect(controller.displayName, isNull);
    });

    test('新建账本会清空 SAF 目标，避免写回旧文件', () {
      final controller = LedgerController();
      controller.openText('', null, uri: uri, name: 'me.bean');
      controller.newLedger(withDefaultAccounts: false);

      expect(controller.filePath, isNull);
      expect(controller.contentUri, isNull);
      expect(controller.displayName, isNull);
      expect(controller.dirty, isFalse);
    });

    test('markSaved 可同步 SAF 目标并清除未保存标记', () {
      final controller = LedgerController();
      controller.openText('', null, uri: uri, name: 'me.bean');
      controller.addAccount(date: '2026-01-01', account: 'Assets:Cash');
      expect(controller.dirty, isTrue);

      final savedUri = Uri.parse(
        'content://com.android.externalstorage.documents/document/primary%3Anew.bean',
      );
      controller.markSaved(null, uri: savedUri, name: 'new.bean');

      expect(controller.contentUri, savedUri);
      expect(controller.displayName, 'new.bean');
      expect(controller.dirty, isFalse);
    });
  });
}
