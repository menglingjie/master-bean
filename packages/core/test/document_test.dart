import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  group('revision', () {
    test('写操作后自增，便于派生数据缓存失效', () {
      final doc = LedgerDocument.parse('2026-01-01 open Assets:Cash\n');
      final start = doc.revision;
      doc.appendTransaction(
        Transaction(
          date: '2026-01-02',
          narration: '午餐',
          postings: [
            Posting('Expenses:Food', Amount(Decimal.parse('10'), 'CNY')),
            Posting('Assets:Cash', Amount(Decimal.parse('-10'), 'CNY')),
          ],
        ),
      );
      expect(doc.revision, greaterThan(start));

      final afterAppend = doc.revision;
      expect(doc.transactions.single.txn.narration, '午餐'); // 读操作不改变版本号
      expect(doc.revision, afterAppend);

      doc.deleteTransaction(doc.transactions.single);
      expect(doc.revision, greaterThan(afterAppend));
    });
  });

  group('appendTransaction', () {
    test('自动平衡并追加到文件末尾', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n2026-01-01 open Assets:Bank\n',
      );
      doc.appendTransaction(
        Transaction(
          date: '2026-01-02',
          payee: '公司楼下',
          narration: '午餐',
          postings: [
            Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
            const Posting('Assets:Bank'),
          ],
        ),
      );
      expect(
        doc.toText(),
        '2026-01-01 open Expenses:Food\n2026-01-01 open Assets:Bank\n'
        '\n'
        '2026-01-02 * "公司楼下" "午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n',
      );
      // 追加后重新解析仍平衡
      final reparsed = LedgerDocument.parse(doc.toText());
      expect(checkBalance(reparsed.transactions.single.txn).balanced, isTrue);
    });

    test('连续追加两笔，格式与平衡均正确', () {
      final doc = LedgerDocument.parse('');
      for (final (i, day) in ['02', '03'].indexed) {
        doc.appendTransaction(
          Transaction(
            date: '2026-01-$day',
            narration: '午餐$i',
            postings: [
              Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
              const Posting('Assets:Bank'),
            ],
          ),
        );
      }
      expect(
        doc.toText(),
        '2026-01-02 * "" "午餐0"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n'
        '\n'
        '2026-01-03 * "" "午餐1"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n',
      );
      final reparsed = LedgerDocument.parse(doc.toText());
      expect(reparsed.transactions, hasLength(2));
      for (final t in reparsed.transactions) {
        expect(checkBalance(t.txn).balanced, isTrue);
      }
    });

    test('appendOpen 追加账户并拒绝重复', () {
      final doc = LedgerDocument.parse('');
      doc.appendOpen(
        date: '2026-12-04',
        account: 'Assets:Cash',
        currencies: ['CNY'],
      );
      doc.appendOpen(date: '2026-12-04', account: 'Expenses:Food');
      expect(
        doc.toText(),
        '2026-12-04 open Assets:Cash CNY\n'
        '\n'
        '2026-12-04 open Expenses:Food\n',
      );
      expect(doc.openDirectives, hasLength(2));
      expect(
        () => doc.appendOpen(date: '2026-12-04', account: 'Assets:Cash'),
        throwsStateError,
      );
      expect(
        () => doc.appendOpen(date: '2026-12-04', account: 'Foo:Bar'),
        throwsArgumentError,
      );
      expect(
        () => doc.appendOpen(
          date: '2026-12-04',
          account: 'Assets:Bank',
          currencies: ['cny'],
        ),
        throwsArgumentError,
      );
    });

    test('appendOpen 支持备注名称 meta 并可解析', () {
      final doc = LedgerDocument.parse('');
      doc.appendOpen(
        date: '2026-01-01',
        account: 'Liabilities:CreditCard:CMB',
        currencies: ['CNY'],
        name: '招行信用卡',
      );
      expect(
        doc.toText(),
        '2026-01-01 open Liabilities:CreditCard:CMB CNY\n'
        '  name: "招行信用卡"\n',
      );
      final reparsed = LedgerDocument.parse(doc.toText());
      expect(reparsed.openDirectives.single.name, '招行信用卡');
      expect(reparsed.openDirectives.single.date, '2026-01-01');
    });

    test('别名含特殊字符时不破坏 open 指令且可还原', () {
      final doc = LedgerDocument.parse('');
      doc.appendOpen(
        date: '2026-01-01',
        account: 'Assets:Cash',
        name: '现金\n2026-01-02 open Assets:Fake',
      );
      final text = doc.toText();
      expect(
        text,
        r'2026-01-01 open Assets:Cash'
        '\n'
        r'  name: "现金\n2026-01-02 open Assets:Fake"'
        '\n',
      );
      // 换行被转义，open 指令只有一行，不会生成伪造条目
      expect(text.split('\n').where((l) => l.isNotEmpty), hasLength(2));

      final reparsed = LedgerDocument.parse(text);
      expect(reparsed.openDirectives, hasLength(1));
      expect(
        reparsed.openDirectives.single.name,
        '现金\n2026-01-02 open Assets:Fake',
      );
    });

    test('updateOpenName 支持含特殊字符的别名', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n  name: "银行卡"\n',
      );
      final entry = doc.openDirectives.single;
      doc.updateOpenName(entry, '他说"你好"\n第二行');
      final reparsed = LedgerDocument.parse(doc.toText());
      expect(reparsed.openDirectives.single.name, '他说"你好"\n第二行');
      expect(reparsed.openDirectives, hasLength(1));
    });

    test('updateOpenName 新增/修改/删除别名并保留其他 meta', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n'
        '  note: "工资卡"\n',
      );
      final entry = doc.openDirectives.single;

      doc.updateOpenName(entry, '银行卡');
      var open = doc.openDirectives.single;
      expect(open.name, '银行卡');
      expect(doc.toText(), contains('  note: "工资卡"'));
      expect(doc.toText(), contains('  name: "银行卡"'));

      doc.updateOpenName(open, '储蓄卡');
      open = doc.openDirectives.single;
      expect(open.name, '储蓄卡');
      expect(doc.toText(), isNot(contains('银行卡')));
      // name 行只有一条
      expect('name:'.allMatches(doc.toText()).length, 1);

      doc.updateOpenName(open, null);
      expect(doc.openDirectives.single.name, isNull);
      expect(doc.toText(), isNot(contains('name:')));
      expect(doc.toText(), contains('  note: "工资卡"'));
    });

    test('replaceTransaction 原位置编辑且重新校验', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n'
        '\n'
        '2026-01-03 * "地铁"\n'
        '  Expenses:Transport  5.00 CNY\n'
        '  Assets:Bank  -5.00 CNY\n',
      );
      final target = doc.transactions.first;
      doc.replaceTransaction(
        target,
        Transaction(
          date: '2026-01-02',
          narration: '午餐改',
          postings: [
            Posting('Expenses:Food', Amount(Decimal.parse('40'), 'CNY')),
            const Posting('Assets:Bank'),
          ],
        ),
      );
      final txns = doc.transactions.toList();
      expect(txns, hasLength(2));
      expect(txns.first.txn.narration, '午餐改');
      expect(txns.first.txn.postings.last.amount.toString(), '-40.00 CNY');
      expect(txns.last.txn.narration, '地铁');
      expect(checkBalance(txns.first.txn).balanced, isTrue);
      // 编辑不平衡的交易抛错
      expect(
        () => doc.replaceTransaction(
          txns.last,
          Transaction(
            date: '2026-01-03',
            postings: [
              Posting('Expenses:Food', Amount(Decimal.parse('40'), 'CNY')),
              Posting('Assets:Bank', Amount(Decimal.parse('-30'), 'CNY')),
            ],
          ),
        ),
        throwsStateError,
      );
    });

    test('deleteTransaction 删除指定交易且不影响其他内容', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Expenses:Food\n'
        '\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n'
        '\n'
        '2026-01-03 * "地铁"\n'
        '  Expenses:Transport  5.00 CNY\n'
        '  Assets:Bank  -5.00 CNY\n',
      );
      doc.deleteTransaction(doc.transactions.first);
      expect(doc.transactions, hasLength(1));
      expect(doc.transactions.single.txn.narration, '地铁');
      expect(doc.toText(), isNot(contains('午餐')));
      expect(doc.toText(), contains('2026-01-01 open Expenses:Food'));
      // 删除后重新解析正常
      expect(LedgerDocument.parse(doc.toText()).transactions, hasLength(1));
      // 再次删除同一条目（已不存在）抛错
      final gone = doc.transactions.single;
      doc.deleteTransaction(gone);
      expect(() => doc.deleteTransaction(gone), throwsStateError);
    });

    test('appendClose 关闭账户并防止重复', () {
      final doc = LedgerDocument.parse('2026-01-01 open Assets:Bank CNY\n');
      doc.appendClose(date: '2026-12-05', account: 'Assets:Bank');
      expect(doc.toText(), contains('2026-12-05 close Assets:Bank'));
      expect(doc.entries.whereType<CloseEntry>(), hasLength(1));
      expect(
        () => doc.appendClose(date: '2026-12-05', account: 'Assets:Bank'),
        throwsStateError,
      );
      expect(
        () => doc.appendClose(date: '2026-12-05', account: 'Assets:None'),
        throwsStateError,
      );
    });

    test('reopenAccount 移除 close 指令并保留交易', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n',
      );
      doc.appendClose(date: '2026-12-05', account: 'Assets:Bank');
      expect(doc.entries.whereType<CloseEntry>(), hasLength(1));

      doc.reopenAccount(account: 'Assets:Bank');
      expect(doc.entries.whereType<CloseEntry>(), isEmpty);
      expect(doc.toText(), isNot(contains('close Assets:Bank')));
      expect(doc.transactions, hasLength(1));

      // 重新开启后可再次关闭并重新开启
      doc.appendClose(date: '2026-12-06', account: 'Assets:Bank');
      doc.reopenAccount(account: 'Assets:Bank');
      expect(doc.entries.whereType<CloseEntry>(), isEmpty);

      // 未关闭或未开户时抛错
      expect(() => doc.reopenAccount(account: 'Assets:Bank'), throwsStateError);
      expect(() => doc.reopenAccount(account: 'Assets:None'), throwsStateError);
    });

    test('editAccount 修改日期货币别名与账户名级联', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n'
        '  name: "银行卡"\n'
        '2026-01-01 open Assets:Bank:ICBC CNY\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank  -35.00 CNY\n'
        '2026-01-03 balance Assets:Bank  9965 CNY\n',
      );
      final entry = doc.openDirectives.first;
      doc.editAccount(
        entry,
        date: '2025-06-01',
        account: 'Assets:Bank:CMB',
        currencies: ['CNY', 'USD'],
        name: '招行储蓄卡',
      );

      final open = doc.openDirectives.first;
      expect(open.date, '2025-06-01');
      expect(open.account, 'Assets:Bank:CMB');
      expect(open.currencies, ['CNY', 'USD']);
      expect(open.name, '招行储蓄卡');
      // 级联：posting 与 balance 中的账户名更新，且不影响 Assets:Bank:ICBC
      expect(
        doc.transactions.single.txn.postings.last.account,
        'Assets:Bank:CMB',
      );
      expect(doc.toText(), contains('balance Assets:Bank:CMB'));
      expect(doc.toText(), contains('open Assets:Bank:ICBC CNY'));
      expect(doc.toText(), isNot(contains('Assets:Bank  -35')));
      // 重命名后重新解析一致
      final reparsed = LedgerDocument.parse(doc.toText());
      expect(reparsed.openDirectives.length, 2);
    });

    test('editAccount 失败时 revision 不变且不修改文档', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n'
        '2026-01-01 open Assets:Cash CNY\n',
      );
      final entry = doc.openDirectives.first;
      final before = doc.revision;
      final beforeText = doc.toText();

      // 非法日期
      expect(
        () => doc.editAccount(entry, date: '2026/01/01'),
        throwsArgumentError,
      );
      expect(doc.revision, before);
      expect(doc.toText(), beforeText);

      // 非法账户
      expect(
        () => doc.editAccount(entry, account: 'Foo:Bar'),
        throwsArgumentError,
      );
      expect(doc.revision, before);
      expect(doc.toText(), beforeText);

      // 非法币种
      expect(
        () => doc.editAccount(entry, currencies: ['cny']),
        throwsArgumentError,
      );
      expect(doc.revision, before);
      expect(doc.toText(), beforeText);

      // 目标账户已存在
      expect(
        () => doc.editAccount(entry, account: 'Assets:Cash'),
        throwsStateError,
      );
      expect(doc.revision, before);
      expect(doc.toText(), beforeText);

      // 所有失败都不替换条目，旧引用仍可继续使用
      expect(doc.openDirectives.first, same(entry));
    });

    test('editAccount 成功编辑只推进一次 revision 并返回新条目', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Bank CNY\n'
        '  name: "银行卡"\n',
      );
      final entry = doc.openDirectives.single;
      final before = doc.revision;

      final updated = doc.editAccount(
        entry,
        date: '2025-06-01',
        account: 'Assets:Bank:CMB',
        currencies: ['CNY', 'USD'],
        name: '招行卡',
      );

      // 组合修改（日期 + 账户名级联 + 币种 + 别名）只产生一次版本变更
      expect(doc.revision, before + 1);
      expect(updated.date, '2025-06-01');
      expect(updated.account, 'Assets:Bank:CMB');
      expect(updated.currencies, ['CNY', 'USD']);
      expect(updated.name, '招行卡');
      // 返回的对象就是文档中的当前条目
      expect(doc.openDirectives.single, same(updated));
    });

    test('editAccount 连续编辑可复用返回的新引用', () {
      final doc = LedgerDocument.parse('2026-01-01 open Assets:Bank CNY\n');
      final first = doc.openDirectives.single;

      final updated = doc.editAccount(first, date: '2026-01-02');
      // 用返回的新引用继续编辑，不会因旧引用失效而失败
      final again = doc.editAccount(updated, name: '新别名');
      expect(again.date, '2026-01-02');
      expect(again.name, '新别名');
      expect(doc.openDirectives.single.name, '新别名');

      // 继续使用已失效的旧引用会明确报错，提示调用方更新引用
      expect(() => doc.editAccount(first, name: '旧引用'), throwsStateError);
    });

    test('updateOpenName 返回新条目且只推进一次 revision', () {
      final doc = LedgerDocument.parse('2026-01-01 open Assets:Bank CNY\n');
      final entry = doc.openDirectives.single;
      final before = doc.revision;

      final updated = doc.updateOpenName(entry, '银行卡');
      expect(doc.revision, before + 1);
      expect(updated.name, '银行卡');
      expect(doc.openDirectives.single, same(updated));

      // 删除别名同样返回新条目并只推进一次
      final removed = doc.updateOpenName(updated, null);
      expect(doc.revision, before + 2);
      expect(removed.name, isNull);
      expect(doc.openDirectives.single, same(removed));

      // 旧引用失效后继续编辑会报错
      expect(() => doc.updateOpenName(entry, '旧引用'), throwsStateError);
    });

    test('metadata key 非法时拒绝写入', () {
      final doc = LedgerDocument.parse('');
      expect(
        () => doc.appendOpen(
          date: '2026-01-01',
          account: 'Assets:Bank',
          metadata: {'Type': 'broker'},
        ),
        throwsArgumentError,
      );
      expect(
        () => doc.appendCommodity(
          date: '2026-01-01',
          currency: 'AAPL',
          metadata: {'type': 'stock', 'bad key': 'x'},
        ),
        throwsArgumentError,
      );
      expect(
        () => doc.appendPrice(
          date: '2026-01-01',
          commodity: 'AAPL',
          amount: Amount(Decimal.parse('1.5'), 'USD'),
          metadata: {'source': 'manual'},
        ),
        returnsNormally,
      );
      // 非法 key 不写入任何条目
      expect(doc.commodities, isEmpty);
      expect(doc.prices, hasLength(1));
    });

    test('commodity 与 price 的 metadata 含特殊字符可往返', () {
      final doc = LedgerDocument.parse('');
      doc.appendCommodity(
        date: '2026-01-01',
        currency: 'AAPL',
        metadata: {'name': '苹果\n公司', 'code': 'AAPL"US'},
      );
      doc.appendPrice(
        date: '2026-01-02',
        commodity: 'AAPL',
        amount: Amount(Decimal.parse('150.00'), 'USD'),
        metadata: {'source': '报价\n"API"'},
      );

      final reparsed = LedgerDocument.parse(doc.toText());
      final commodity = reparsed.commodities.single;
      expect(commodity.metadata, {'name': '苹果\n公司', 'code': 'AAPL"US'});
      final price = reparsed.prices.single;
      expect(price.metadata, {'source': '报价\n"API"'});
      expect(price.amount.toString(), '150.00 USD');
    });

    test('券商分组重命名级联现金、证券账户与历史交易', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Investments:HTZQ\n'
        '  name: "华泰证券"\n'
        '  type: "broker"\n'
        '2026-01-01 open Assets:Investments:HTZQ:Cash CNY\n'
        '2026-01-01 open Assets:Investments:HTZQ:SH-600519 SH-600519\n'
        '2026-01-05 * "买入"\n'
        '  Assets:Investments:HTZQ:Cash  -150000 CNY\n'
        '  Assets:Investments:HTZQ:SH-600519  100 SH-600519 {1500 CNY, 2026-01-05}\n',
      );
      doc.editAccount(
        doc.openDirectives.first,
        account: 'Assets:Investments:ZTSY',
      );
      expect(
        doc.openDirectives.map((e) => e.account),
        containsAll([
          'Assets:Investments:ZTSY',
          'Assets:Investments:ZTSY:Cash',
          'Assets:Investments:ZTSY:SH-600519',
        ]),
      );
      expect(doc.toText(), isNot(contains('HTZQ')));
      final sale = doc.transactions.single;
      expect(sale.txn.postings.first.account, 'Assets:Investments:ZTSY:Cash');
      expect(
        sale.txn.postings.last.account,
        'Assets:Investments:ZTSY:SH-600519',
      );
      expect(sale.txn.postings.last.cost!.date, '2026-01-05');
      expect(checkBalance(sale.txn).balanced, isTrue);
    });

    test('renameAccount 只更新账户引用，保留摘要、metadata 与注释', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Assets:Bank\n'
        '  name: "工资卡"\n'
        '  memo: "Assets:Bank 是主账户"\n'
        '2026-01-01 open Assets:Bank:ICBC CNY\n'
        '2026-01-02 * "Assets:Bank" "从 Assets:Bank 取款"\n'
        '  Assets:Bank  -100 CNY ; Assets:Bank 行内备注\n'
        '  Assets:Cash   100 CNY\n'
        '  memo: "Assets:Bank 转账"\n'
        '2026-01-03 balance Assets:Bank  900 CNY ; Assets:Bank 余额\n'
        '2026-01-04 close Assets:Bank\n'
        '; 备注：Assets:Bank 已停用\n',
      );

      doc.renameAccount('Assets:Bank', 'Assets:CMB');

      // 账户指令与 posting 的账户引用更新
      expect(doc.openDirectives.map((e) => e.account), [
        'Assets:CMB',
        'Assets:Bank:ICBC',
      ]);
      final open = doc.openDirectives.first;
      expect(open.metadata['name'], '工资卡');
      expect(open.metadata['memo'], 'Assets:Bank 是主账户');
      final txn = doc.transactions.single.txn;
      expect(txn.postings.first.account, 'Assets:CMB');
      expect(txn.postings.last.account, 'Assets:Cash');
      expect(
        doc.entries.whereType<BalanceEntry>().single.account,
        'Assets:CMB',
      );
      expect(doc.entries.whereType<CloseEntry>().single.account, 'Assets:CMB');

      // 摘要、收款方、metadata、注释原文保持不变
      expect(txn.payee, 'Assets:Bank');
      expect(txn.narration, '从 Assets:Bank 取款');
      expect(doc.toText(), contains('  memo: "Assets:Bank 是主账户"'));
      expect(doc.toText(), contains('  memo: "Assets:Bank 转账"'));
      expect(doc.toText(), contains('; Assets:Bank 行内备注'));
      expect(doc.toText(), contains('; Assets:Bank 余额'));
      expect(doc.toText(), contains('; 备注：Assets:Bank 已停用'));
      // 更长账户名不受影响
      expect(doc.toText(), contains('open Assets:Bank:ICBC CNY'));

      // 重新解析后结构一致
      final reparsed = LedgerDocument.parse(doc.toText());
      expect(reparsed.openDirectives.map((e) => e.account), [
        'Assets:CMB',
        'Assets:Bank:ICBC',
      ]);
      expect(
        reparsed.transactions.single.txn.postings.first.account,
        'Assets:CMB',
      );
    });

    test('renameAccount 不修改 RawEntry 中的旧账户文本', () {
      final doc = LedgerDocument.parse(
        'option "title" "Assets:Bank"\n'
        '2026-01-01 open Assets:Bank CNY\n',
      );
      doc.renameAccount('Assets:Bank', 'Assets:CMB');
      expect(doc.toText(), contains('option "title" "Assets:Bank"'));
      expect(doc.toText(), contains('open Assets:CMB CNY'));
    });

    test('少于两条 posting 抛 ArgumentError（拒绝空交易）', () {
      final doc = LedgerDocument.parse('');
      // 零条 posting
      expect(
        () => doc.appendTransaction(
          Transaction(date: '2026-01-02', postings: const []),
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('至少需要两条'),
          ),
        ),
      );
      // 一条 posting
      expect(
        () => doc.appendTransaction(
          Transaction(
            date: '2026-01-02',
            postings: [
              Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
            ],
          ),
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('至少需要两条'),
          ),
        ),
      );
      // 被拒绝后账本未产生空交易
      expect(doc.transactions, isEmpty);
      expect(doc.toText(), isEmpty);
    });

    test('replaceTransaction 同样拒绝少于两条 posting', () {
      final doc = LedgerDocument.parse(
        '2026-01-01 open Expenses:Food CNY\n'
        '2026-01-01 open Assets:Bank CNY\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35 CNY\n'
        '  Assets:Bank  -35 CNY\n',
      );
      final entry = doc.transactions.single;
      expect(
        () => doc.replaceTransaction(
          entry,
          Transaction(date: '2026-01-03', postings: const []),
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('至少需要两条'),
          ),
        ),
      );
      // 原交易保持不变
      expect(doc.transactions, hasLength(1));
      expect(doc.transactions.single.txn.postings, hasLength(2));
    });

    test('不平衡且无法补全时抛 StateError', () {
      final doc = LedgerDocument.parse('');
      expect(
        () => doc.appendTransaction(
          Transaction(
            date: '2026-01-02',
            postings: [
              Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
              Posting('Assets:Bank', Amount(Decimal.parse('-30'), 'CNY')),
            ],
          ),
        ),
        throwsStateError,
      );
    });

    test('非法账户与日期抛 ArgumentError', () {
      final doc = LedgerDocument.parse('');
      expect(
        () => doc.appendTransaction(
          Transaction(
            date: '2026-01-02',
            postings: [
              Posting('Foo:Bar', Amount(Decimal.parse('35'), 'CNY')),
              const Posting('Assets:Bank'),
            ],
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => doc.appendTransaction(
          Transaction(
            date: '01/02',
            postings: [
              Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
              const Posting('Assets:Bank'),
            ],
          ),
        ),
        throwsArgumentError,
      );
    });

    test('非法 posting 金额币种抛 ArgumentError 并指出账户与币种', () {
      final doc = LedgerDocument.parse('');
      for (final currency in ['cny', '', '¥']) {
        expect(
          () => doc.appendTransaction(
            Transaction(
              date: '2026-01-02',
              postings: [
                Posting('Expenses:Food', Amount(Decimal.parse('35'), currency)),
                const Posting('Assets:Bank'),
              ],
            ),
          ),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              allOf(
                contains('Expenses:Food'),
                contains(currency.isEmpty ? '空字符串' : currency),
              ),
            ),
          ),
          reason: '币种 "$currency" 应被拒绝',
        );
      }
      // 校验失败不写入任何交易
      expect(doc.transactions, isEmpty);
    });

    test('合法币种交易保存后重新解析不是 complex', () {
      final doc = LedgerDocument.parse('');
      doc.appendTransaction(
        Transaction(
          date: '2026-01-02',
          narration: '午餐',
          postings: [
            Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
            const Posting('Assets:Bank'),
          ],
        ),
      );
      final reparsed = LedgerDocument.parse(doc.toText());
      expect(reparsed.transactions.single.hasComplexPostings, isFalse);
      expect(checkBalance(reparsed.transactions.single.txn).balanced, isTrue);
    });
  });
}
