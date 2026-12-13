import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  group('LedgerController.adjustBalance', () {
    test('期初：自动补建期初权益账户并写入余额', () {
      final controller = LedgerController(
        document: LedgerDocument.parse('2026-01-01 open Assets:Cash\n'),
      );

      controller.adjustBalance(
        account: 'Assets:Cash',
        date: '2026-01-01',
        actualAmounts: {'CNY': Decimal.fromInt(1000)},
      );

      expect(controller.dirty, isTrue);
      expect(
        controller.doc.openDirectives.map((e) => e.account),
        contains('Equity:Opening-Balances'),
      );
      final report = controller.report;
      expect(
        report.lines
            .firstWhere((l) => l.account == 'Assets:Cash')
            .amounts['CNY']!
            .toPlainString(),
        '1000',
      );
      expect(report.trialResiduals['CNY']!.toPlainString(), '0');
      expect(controller.doc.transactions.last.txn.narration, '期初余额');
    });

    test('对账：差额走余额调整权益账户，且试算平衡', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-01 open Assets:Bank\n'
          '2026-01-01 open Equity:Opening-Balances\n'
          '2026-01-02 * "" "工资"\n'
          '  Assets:Bank  20000 CNY\n'
          '  Equity:Opening-Balances  -20000 CNY\n',
        ),
      );

      controller.adjustBalance(
        account: 'Assets:Bank',
        date: '2026-02-01',
        actualAmounts: {'CNY': Decimal.parse('19950')},
      );

      expect(
        controller.doc.openDirectives.any(
          (e) => e.account == LedgerController.balanceAdjustmentsAccount,
        ),
        isTrue,
      );
      final report = controller.report;
      expect(
        report.lines
            .firstWhere((l) => l.account == 'Assets:Bank')
            .amounts['CNY']!
            .toPlainString(),
        '19950',
      );
      expect(report.trialResiduals['CNY']!.toPlainString(), '0');
      expect(controller.doc.transactions.last.txn.narration, '余额调整');
    });

    test('账面与实际一致时不改动账本', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-01 open Assets:Bank\n'
          '2026-01-02 * "" "工资"\n'
          '  Assets:Bank  20000 CNY\n'
          '  Equity:Opening-Balances  -20000 CNY\n',
        ),
      );
      final before = controller.doc.toText();
      final revision = controller.doc.revision;

      controller.adjustBalance(
        account: 'Assets:Bank',
        date: '2026-02-01',
        actualAmounts: {'CNY': Decimal.fromInt(20000)},
      );

      expect(controller.doc.toText(), before);
      expect(controller.doc.revision, revision);
      expect(controller.dirty, isFalse);
    });

    test('负债账户按界面正数输入，账本写回负余额', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-01 open Liabilities:CreditCard\n'
          '2026-01-02 * "" "刷卡"\n'
          '  Expenses:Shopping  50 CNY\n'
          '  Liabilities:CreditCard  -50 CNY\n',
        ),
      );

      controller.adjustBalance(
        account: 'Liabilities:CreditCard',
        date: '2026-02-01',
        actualAmounts: {'CNY': Decimal.fromInt(100)},
        negated: true,
      );

      expect(
        controller.report.lines
            .firstWhere((l) => l.account == 'Liabilities:CreditCard')
            .amounts['CNY']!
            .toPlainString(),
        '-100',
      );
      expect(controller.doc.transactions.last.txn.narration, '余额调整');
    });
  });
}
