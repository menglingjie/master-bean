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

      expect(controller.transactions.map((e) => e.txn.date), [
        '2026-06-12',
        '2026-06-10',
        '2026-06-08',
      ]);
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

      expect(controller.transactions.map((e) => e.txn.narration), [
        '后录入',
        '先录入',
      ]);
    });
  });

  group('LedgerController 收支概览', () {
    void expectAmount(
      Map<String, Decimal> values,
      String currency,
      String expected,
    ) {
      expect(values[currency]!.toPlainString(), expected);
    }

    test('普通支出与收入：支出35、收入12000、结余11965', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-02 * "午餐"\n'
          '  Expenses:Food  35 CNY\n'
          '  Assets:Cash  -35 CNY\n'
          '2026-01-03 * "工资"\n'
          '  Income:Salary  -12000 CNY\n'
          '  Assets:Cash  12000 CNY\n',
        ),
      );

      final summary = controller.summary();
      expectAmount(summary.expense, 'CNY', '35');
      expectAmount(summary.income, 'CNY', '12000');
      expectAmount(summary.net, 'CNY', '11965');
    });

    test('费用退款冲减支出：消费100、退款30后支出70', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-02 * "消费"\n'
          '  Expenses:Food  100 CNY\n'
          '  Assets:Cash  -100 CNY\n'
          '2026-01-03 * "退款"\n'
          '  Expenses:Food  -30 CNY\n'
          '  Assets:Cash  30 CNY\n',
        ),
      );

      final summary = controller.summary();
      expectAmount(summary.expense, 'CNY', '70');
      expect(summary.income, isEmpty);
      expectAmount(summary.net, 'CNY', '-70');
    });

    test('净退款：支出为负数、结余为正数', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-02 * "退款"\n'
          '  Expenses:Food  -40 CNY\n'
          '  Assets:Cash  40 CNY\n',
        ),
      );

      final summary = controller.summary();
      expectAmount(summary.expense, 'CNY', '-40');
      expect(summary.income, isEmpty);
      expectAmount(summary.net, 'CNY', '40');
    });

    test('收入红冲冲减收入：工资1000、红冲200后收入800', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-02 * "工资"\n'
          '  Income:Salary  -1000 CNY\n'
          '  Assets:Cash  1000 CNY\n'
          '2026-01-03 * "工资红冲"\n'
          '  Income:Salary  200 CNY\n'
          '  Assets:Cash  -200 CNY\n',
        ),
      );

      final summary = controller.summary();
      expect(summary.expense, isEmpty);
      expectAmount(summary.income, 'CNY', '800');
      expectAmount(summary.net, 'CNY', '800');
    });

    test('资产与负债账户之间的转账不计入收支', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-02 * "银行取现"\n'
          '  Assets:Cash  100 CNY\n'
          '  Assets:Bank  -100 CNY\n'
          '2026-01-03 * "偿还信用卡"\n'
          '  Liabilities:CreditCard  50 CNY\n'
          '  Assets:Bank  -50 CNY\n',
        ),
      );

      final summary = controller.summary();
      expect(summary.expense, isEmpty);
      expect(summary.income, isEmpty);
      expect(summary.net, isEmpty);
    });

    test('投资收益不计日常收支，投资费用及退款计入支出', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-02 * "手续费"\n'
          '  Expenses:Investments:Fees  15 CNY\n'
          '  Assets:Cash  -15 CNY\n'
          '2026-01-03 * "手续费退回"\n'
          '  Expenses:Investments:Fees  -5 CNY\n'
          '  Assets:Cash  5 CNY\n'
          '2026-01-04 * "分红"\n'
          '  Income:Investments:Dividends  -500 CNY\n'
          '  Assets:Cash  500 CNY\n'
          '2026-01-05 * "已实现收益"\n'
          '  Income:Investments:Gains  -100 CNY\n'
          '  Assets:Cash  100 CNY\n',
        ),
      );

      final summary = controller.summary();
      expectAmount(summary.expense, 'CNY', '10');
      expect(summary.income, isEmpty);
      expectAmount(summary.net, 'CNY', '-10');
    });

    test('手工投资利息不计日常收支，并进入投资报表其他收入', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-04 * "投资利息"\n'
          '  Income:Investments:Interest  -20 CNY\n'
          '  Assets:Cash                  20 CNY\n'
          '2026-01-05 * "已实现收益"\n'
          '  Income:Investments:Gains    -100 CNY\n'
          '  Assets:Cash                 100 CNY\n',
        ),
      );

      final summary = controller.summary();
      expect(summary.expense, isEmpty);
      expect(summary.income, isEmpty);
      expect(summary.net, isEmpty);
      expectAmount(controller.investmentReport.otherIncome, 'CNY', '20');
      expectAmount(controller.investmentReport.realizedGain, 'CNY', '100');
    });

    test('月份过滤只统计指定月，全部月份再合计', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-02 * "一月消费"\n'
          '  Expenses:Food  35 CNY\n'
          '  Assets:Cash  -35 CNY\n'
          '2026-01-03 * "一月工资"\n'
          '  Income:Salary  -1000 CNY\n'
          '  Assets:Cash  1000 CNY\n'
          '2026-02-01 * "二月消费"\n'
          '  Expenses:Food  5 CNY\n'
          '  Assets:Cash  -5 CNY\n',
        ),
      );

      final january = controller.summary(month: '2026-01');
      expectAmount(january.expense, 'CNY', '35');
      expectAmount(january.income, 'CNY', '1000');
      expectAmount(january.net, 'CNY', '965');

      final february = controller.summary(month: '2026-02');
      expectAmount(february.expense, 'CNY', '5');
      expect(february.income, isEmpty);
      expectAmount(february.net, 'CNY', '-5');

      final all = controller.summary();
      expectAmount(all.expense, 'CNY', '40');
      expectAmount(all.income, 'CNY', '1000');
      expectAmount(all.net, 'CNY', '960');
    });

    test('多币种一正一负时保留各币种结余方向', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-02 * "工资"\n'
          '  Income:Salary  -1000 CNY\n'
          '  Assets:Bank  1000 CNY\n'
          '2026-01-03 * "美元支出"\n'
          '  Expenses:Food  50 USD\n'
          '  Assets:Cash  -50 USD\n',
        ),
      );

      final summary = controller.summary();
      expectAmount(summary.net, 'CNY', '1000');
      expectAmount(summary.net, 'USD', '-50');
    });

    test('complex 交易与报表口径一致，普通金额腿也整笔跳过', () {
      final document = LedgerDocument.parse(
        '2026-01-02 * "complex"\n'
        '  Expenses:Food  35 CNY\n'
        '  Assets:Cash  -35 CNY\n'
        '  Assets:Stock  1 AAPL {{100 USD}}\n',
      );
      expect(document.transactions.single.hasComplexPostings, isTrue);
      final controller = LedgerController(document: document);

      expect(controller.summary().expense, isEmpty);
      expect(controller.summary().net, isEmpty);
      expect(controller.report.linesUnder('Expenses'), isEmpty);
    });

    test('多币种分别汇总，退款与红冲不跨币种抵扣', () {
      final controller = LedgerController(
        document: LedgerDocument.parse(
          '2026-01-02 * "人民币消费"\n'
          '  Expenses:Food  100 CNY\n'
          '  Assets:Cash  -100 CNY\n'
          '2026-01-03 * "人民币退款"\n'
          '  Expenses:Food  -20 CNY\n'
          '  Assets:Cash  20 CNY\n'
          '2026-01-04 * "美元消费"\n'
          '  Expenses:Food  10 USD\n'
          '  Assets:Cash  -10 USD\n'
          '2026-01-05 * "美元退款"\n'
          '  Expenses:Food  -2 USD\n'
          '  Assets:Cash  2 USD\n'
          '2026-01-06 * "人民币收入"\n'
          '  Income:Salary  -1000 CNY\n'
          '  Assets:Cash  1000 CNY\n'
          '2026-01-07 * "美元收入"\n'
          '  Income:Salary  -100 USD\n'
          '  Assets:Cash  100 USD\n',
        ),
      );

      final summary = controller.summary();
      expectAmount(summary.expense, 'CNY', '80');
      expectAmount(summary.expense, 'USD', '8');
      expectAmount(summary.income, 'CNY', '1000');
      expectAmount(summary.income, 'USD', '100');
      expectAmount(summary.net, 'CNY', '920');
      expectAmount(summary.net, 'USD', '92');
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

  group('LedgerController iOS 书签状态', () {
    const bookmark = 'Ym9va21hcms=';

    test('从书签打开时记录目标与显示名', () {
      final controller = LedgerController();
      controller.openText(
        '2026-01-01 open Assets:Cash CNY\n',
        null,
        iosBookmark: bookmark,
        name: 'me.bean',
      );

      expect(controller.filePath, isNull);
      expect(controller.contentUri, isNull);
      expect(controller.iosBookmark, bookmark);
      expect(controller.displayName, 'me.bean');
      expect(controller.dirty, isFalse);
    });

    test('打开本地文件或新建账本会清空 iOS 书签', () {
      final controller = LedgerController();
      controller.openText('', null, iosBookmark: bookmark, name: 'me.bean');
      controller.openText('', '/tmp/main.bean');

      expect(controller.filePath, '/tmp/main.bean');
      expect(controller.iosBookmark, isNull);
      expect(controller.displayName, isNull);

      controller.openText('', null, iosBookmark: bookmark, name: 'me.bean');
      controller.newLedger(withDefaultAccounts: false);

      expect(controller.iosBookmark, isNull);
      expect(controller.displayName, isNull);
    });

    test('markSaved 可同步 iOS 书签并清除未保存标记', () {
      final controller = LedgerController();
      controller.openText('', null, iosBookmark: bookmark, name: 'me.bean');
      controller.addAccount(date: '2026-01-01', account: 'Assets:Cash');
      expect(controller.dirty, isTrue);

      controller.markSaved(null, iosBookmark: 'bmV3', name: 'new.bean');

      expect(controller.iosBookmark, 'bmV3');
      expect(controller.displayName, 'new.bean');
      expect(controller.dirty, isFalse);
    });
  });
}
