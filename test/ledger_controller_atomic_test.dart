import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  Directory tempDir(String name) {
    final dir = Directory.systemTemp.createTempSync(name);
    addTearDown(() => dir.deleteSync(recursive: true));
    return dir;
  }

  group('LedgerController 写操作原子化', () {
    test('updatePrices 任一价格非法时文档不产生部分写入', () {
      final controller = LedgerController(
        document: LedgerDocument.parse('2026-01-01 open Assets:Cash CNY\n'),
      );
      final before = controller.doc.toText();
      final revision = controller.doc.revision;
      var notifications = 0;
      controller.addListener(() => notifications++);

      for (final bad in [
        Amount(Decimal.fromInt(0), 'CNY'),
        Amount(Decimal.parse('1.5'), 'cny'),
      ]) {
        expect(
          () => controller.updatePrices(
            date: '2026-01-02',
            prices: {
              'SH-600519': Amount(Decimal.parse('1680'), 'CNY'),
              'BAD-CODE': bad,
            },
          ),
          throwsArgumentError,
        );
      }

      expect(controller.doc.toText(), before);
      expect(controller.doc.revision, revision);
      expect(controller.doc.prices, isEmpty);
      expect(controller.dirty, isFalse);
      expect(notifications, 0);
    });

    test('addBroker 现金账户冲突时不留半个平台账户', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-01 open Assets:Investments:HTZQ:Cash CNY\n',
        ),
      );
      final before = controller.doc.toText();
      final revision = controller.doc.revision;
      var notifications = 0;
      controller.addListener(() => notifications++);

      expect(
        () => controller.addBroker(
          date: '2026-01-02',
          code: 'HTZQ',
          name: '华泰证券',
        ),
        throwsStateError,
      );

      expect(controller.doc.toText(), before);
      expect(controller.doc.revision, revision);
      expect(controller.dirty, isFalse);
      expect(notifications, 0);
      expect(
        controller.accounts.map((a) => a.account),
        isNot(contains('Assets:Investments:HTZQ')),
      );
    });

    test('adjustBalance 自动保存只写入最终文档一次', () async {
      final written = <String>[];
      final controller =
          LedgerController(
              document: LedgerDocument.parse(
                '2026-01-01 open Assets:Bank\n'
                '2026-01-02 * "" "工资"\n'
                '  Assets:Bank  20000 CNY\n'
                '  Equity:Opening-Balances  -20000 CNY\n',
              ),
              logger: AppLogger(enabled: false),
            )
            ..saveExternal = (text) async {
              written.add(text);
              return true;
            };

      controller.adjustBalance(
        account: 'Assets:Bank',
        date: '2026-02-01',
        actualAmounts: {'CNY': Decimal.parse('19950')},
      );
      await Future.delayed(Duration.zero);

      expect(written, hasLength(1));
      expect(
        written.single,
        contains('2026-02-01 open Equity:Balance-Adjustments'),
      );
      expect(written.single, contains('余额调整'));
      expect(written.single, contains('Assets:Bank  -50.00 CNY'));
      expect(controller.dirty, isFalse);
    });

    test('adjustBalance 本地自动保存只通知一次并写入最终文档', () {
      final tmp = tempDir('master_bean_adjust_atomic');
      final path = '${tmp.path}/main.bean';
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-01 open Assets:Bank\n'
          '2026-01-02 * "" "工资"\n'
          '  Assets:Bank  20000 CNY\n'
          '  Equity:Opening-Balances  -20000 CNY\n',
        ),
        logger: AppLogger(enabled: false),
      );
      controller.save(path: path);

      var notifications = 0;
      controller.addListener(() => notifications++);
      controller.adjustBalance(
        account: 'Assets:Bank',
        date: '2026-02-01',
        actualAmounts: {'CNY': Decimal.parse('19950')},
      );

      expect(notifications, 1);
      expect(controller.dirty, isFalse);
      final text = File(path).readAsStringSync();
      expect(text, contains('2026-02-01 open Equity:Balance-Adjustments'));
      expect(text, contains('余额调整'));
      expect(text, contains('Assets:Bank  -50.00 CNY'));
    });

    test('ensureInvestmentAccounts 单独调用会标记 dirty，且返回是否新增', () {
      final controller = LedgerController(
        document: LedgerDocument.parse('2026-01-01 open Assets:Cash CNY\n'),
      );
      var notifications = 0;
      controller.addListener(() => notifications++);

      expect(controller.ensureInvestmentAccounts(date: '2026-01-01'), isTrue);
      expect(controller.dirty, isTrue);
      // 不自行通知：由调用方在完成同一批写入后统一通知一次。
      expect(notifications, 0);
      expect(
        controller.accounts.map((a) => a.account),
        containsAll([
          'Expenses:Investments:Fees',
          'Income:Investments:Gains',
          'Income:Investments:Dividends',
          'Income:Investments:Interest',
        ]),
      );
      expect(
        controller.accounts
            .singleWhere((a) => a.account == 'Income:Investments:Interest')
            .name,
        '投资利息',
      );

      expect(controller.ensureInvestmentAccounts(date: '2026-01-01'), isFalse);
    });

    test('addBroker 本地自动保存只通知一次', () {
      final tmp = tempDir('master_bean_broker_notify');
      final path = '${tmp.path}/main.bean';
      final controller = LedgerController(logger: AppLogger(enabled: false));
      controller.save(path: path);

      var notifications = 0;
      controller.addListener(() => notifications++);
      controller.addBroker(date: '2026-01-02', code: 'HTZQ', name: '华泰证券');

      expect(notifications, 1);
      expect(controller.dirty, isFalse);
      expect(
        File(path).readAsStringSync(),
        contains('Assets:Investments:HTZQ:Cash'),
      );
    });

    test('updatePrices 本地自动保存只通知一次并写入全部价格', () {
      final tmp = tempDir('master_bean_prices_notify');
      final path = '${tmp.path}/main.bean';
      final controller = LedgerController(logger: AppLogger(enabled: false));
      controller.save(path: path);

      var notifications = 0;
      controller.addListener(() => notifications++);
      controller.updatePrices(
        date: '2026-01-02',
        prices: {
          'SH-600519': Amount(Decimal.parse('1680'), 'CNY'),
          'FUND-005827': Amount(Decimal.parse('3.2'), 'CNY'),
        },
      );

      expect(notifications, 1);
      expect(controller.dirty, isFalse);
      final text = File(path).readAsStringSync();
      expect(text, contains('price SH-600519 1680.00 CNY'));
      expect(text, contains('price FUND-005827 3.20 CNY'));
    });
  });
}
