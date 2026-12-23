import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean_core/master_bean_core.dart';

const brokerAccount = 'Assets:Investments:HTZQ';
const cashAccount = '$brokerAccount:Cash';
const securityAccount = '$brokerAccount:SH-600519';
const commodity = 'SH-600519';

Decimal d(String value) => Decimal.parse(value);

LedgerController emptyInvestmentController() {
  final controller = LedgerController();
  controller.addBroker(date: '2026-01-01', code: 'HTZQ', name: '华泰证券');
  controller.addSecurity(
    date: '2026-01-01',
    brokerAccount: brokerAccount,
    commodity: commodity,
    name: '贵州茅台',
    code: '600519',
    market: 'A',
    type: 'stock',
    quoteCurrency: 'CNY',
  );
  controller.dirty = false;
  return controller;
}

LedgerController investmentControllerWithBuy() {
  final controller = emptyInvestmentController();
  controller.addTransaction(
    buildBuy(
      date: '2026-01-05',
      securityAccount: securityAccount,
      cashAccount: cashAccount,
      feeAccount: 'Expenses:Investments:Fees',
      commodity: commodity,
      units: d('100'),
      price: d('1500'),
      currency: 'CNY',
      narration: '买入 贵州茅台',
    ),
  );
  controller.dirty = false;
  return controller;
}

void main() {
  group('LedgerController.adjustInvestmentPosition', () {
    test('期初：自动补建期初权益账户并写入目标持仓', () {
      final controller = emptyInvestmentController();
      controller.adjustInvestmentPosition(
        account: securityAccount,
        commodity: commodity,
        currency: 'CNY',
        date: '2026-01-01',
        targetUnits: d('100'),
        targetCostPerUnit: d('1400'),
        acquiredDate: '2025-06-15',
      );

      expect(controller.dirty, isTrue);
      expect(
        controller.doc.openDirectives.map((e) => e.account),
        contains(openingEquityAccount),
      );
      final entry = controller.doc.transactions.last;
      expect(entry.txn.narration, '期初持仓 贵州茅台');
      expect(entry.txn.postings, hasLength(2));
      expect(entry.txn.postings.any((p) => p.account == cashAccount), isFalse);
      expect(entry.txn.postings.first.cost!.date, '2025-06-15');
      final holding = controller.investmentReport.holdings.single;
      expect(holding.units, d('100'));
      expect(holding.costBasis, d('140000'));
      expect(controller.report.trialResiduals['CNY'], d('0'));
    });

    test('对账：旧批次平掉后重建目标批次，差额走余额调整权益', () {
      final controller = investmentControllerWithBuy();
      controller.adjustInvestmentPosition(
        account: securityAccount,
        commodity: commodity,
        currency: 'CNY',
        date: '2026-02-01',
        targetUnits: d('120'),
        targetCostPerUnit: d('1400'),
      );

      expect(controller.dirty, isTrue);
      expect(
        controller.doc.openDirectives.any(
          (e) => e.account == LedgerController.balanceAdjustmentsAccount,
        ),
        isTrue,
      );
      final entry = controller.doc.transactions.last;
      expect(entry.txn.narration, '持仓调整 贵州茅台');
      final report = controller.investmentReport;
      final holding = report.holdings.single;
      expect(holding.units, d('120'));
      expect(holding.costBasis, d('168000'));
      expect(report.realizedGain, isEmpty);
      expect(controller.report.trialResiduals['CNY'], d('0'));
      // 仅调整持仓，不产生收支或手续费。
      expect(report.fees, isEmpty);
      final summary = controller.summary();
      expect(summary.expense, isEmpty);
      expect(summary.income, isEmpty);
    });

    test('账面与实际一致时不改动账本', () {
      final controller = investmentControllerWithBuy();
      final before = controller.doc.toText();
      final revision = controller.doc.revision;
      controller.adjustInvestmentPosition(
        account: securityAccount,
        commodity: commodity,
        currency: 'CNY',
        date: '2026-02-01',
        targetUnits: d('100'),
        targetCostPerUnit: d('1500'),
      );
      expect(controller.doc.toText(), before);
      expect(controller.doc.revision, revision);
      expect(controller.dirty, isFalse);
    });

    test('目标份额为 0 时清空持仓', () {
      final controller = investmentControllerWithBuy();
      controller.adjustInvestmentPosition(
        account: securityAccount,
        commodity: commodity,
        currency: 'CNY',
        date: '2026-02-01',
        targetUnits: d('0'),
        targetCostPerUnit: d('0'),
      );
      expect(controller.investmentReport.holdings, isEmpty);
      expect(controller.report.trialResiduals['CNY'], d('0'));
    });

    test('已关闭的证券账户拒绝调整且不改动账本', () {
      final controller = investmentControllerWithBuy();
      final broker = controller.accounts
          .where((a) => a.account == brokerAccount)
          .single;
      controller.closeAccount(broker);
      controller.dirty = false;
      final before = controller.doc.toText();
      final revision = controller.doc.revision;
      expect(
        () => controller.adjustInvestmentPosition(
          account: securityAccount,
          commodity: commodity,
          currency: 'CNY',
          date: '2026-02-01',
          targetUnits: d('120'),
          targetCostPerUnit: d('1400'),
        ),
        throwsStateError,
      );
      expect(controller.doc.toText(), before);
      expect(controller.doc.revision, revision);
      expect(controller.dirty, isFalse);
    });

    test('非法参数失败时不补建权益账户', () {
      final controller = emptyInvestmentController();
      final before = controller.doc.toText();
      final revision = controller.doc.revision;
      expect(
        () => controller.adjustInvestmentPosition(
          account: securityAccount,
          commodity: commodity,
          currency: 'CNY',
          date: '2026-02-01',
          targetUnits: d('100'),
          targetCostPerUnit: d('0'),
        ),
        throwsArgumentError,
      );
      expect(controller.doc.toText(), before);
      expect(controller.doc.revision, revision);
      expect(controller.dirty, isFalse);
    });
  });
}
