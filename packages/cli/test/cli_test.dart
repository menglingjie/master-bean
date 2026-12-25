import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:master_bean_cli/runner.dart';
import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

/// 运行 CLI 并捕获 stdout，返回 (退出码, 输出)。
Future<(int, String)> run(
  List<String> args, {
  DataLanguage errorLanguage = DataLanguage.zh,
}) async {
  final buf = StringBuffer();
  final code = await runZoned(
    () => runMbean(args, errorLanguage: errorLanguage),
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) => buf.writeln(line),
    ),
  );
  return (code, buf.toString());
}

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('mbean_test'));
  tearDown(() => tmp.deleteSync(recursive: true));

  String path(String name) => '${tmp.path}/$name';

  group('parsePostingArg', () {
    test('带金额 / 留空 / 非法', () {
      final p = parsePostingArg('Expenses:Food 35.00 CNY');
      expect(p.account, 'Expenses:Food');
      expect(p.amount!.toString(), '35.00 CNY');
      expect(parsePostingArg('Assets:Bank').amount, isNull);
      expect(() => parsePostingArg('Assets:Bank 35'), throwsFormatException);
    });

    test('拒绝非法金额币种', () {
      for (final currency in ['cny', '', '¥']) {
        final input = currency.isEmpty
            ? 'Expenses:Food 35'
            : 'Expenses:Food 35 $currency';
        expect(
          () => parsePostingArg(input),
          throwsFormatException,
          reason: '币种 "$currency" 应被拒绝',
        );
      }
    });

    test('非法币种错误保留 FormatException 并携带结构化错误码', () {
      try {
        parsePostingArg('Expenses:Food 35 cny');
        fail('应抛出 FormatException');
      } on FormatException catch (e) {
        expect(e, isA<CoreStructuredError>());
        final structured = e as CoreStructuredError;
        expect(structured.coreError.code, CoreErrorCode.invalidAmountCurrency);
        expect(structured.coreError.params['account'], 'Expenses:Food');
        expect(structured.coreError.params['currency'], 'cny');
        expect(
          formatCoreError(e, language: DataLanguage.en),
          'Invalid amount currency: "cny" (account Expenses:Food)',
        );
      }
    });
  });

  group('add + check', () {
    test('新账本追加两笔并校验平衡', () async {
      final file = path('main.bean');
      var (code, out) = await run([
        'add',
        file,
        '--date',
        '2026-12-04',
        '--payee',
        '公司楼下',
        '--narration',
        '午餐',
        '--posting',
        'Expenses:Food 35 CNY',
        '--posting',
        'Assets:Bank:ICBC',
      ]);
      expect(code, 0);
      expect(out, contains('已创建账本'));
      expect(
        File(file).readAsStringSync(),
        contains('2026-12-04 * "公司楼下" "午餐"'),
      );

      (code, _) = await run([
        'add',
        file,
        '--date',
        '2026-12-05',
        '--narration',
        '地铁',
        '--posting',
        'Expenses:Transport 5.5 CNY',
        '--posting',
        'Assets:Bank:ICBC',
      ]);
      expect(code, 0);
      // 未填收款方时仍保留收款方位置，写成空串
      expect(File(file).readAsStringSync(), contains('2026-12-05 * "" "地铁"'));

      final doc = LedgerDocument.parse(File(file).readAsStringSync());
      expect(doc.transactions, hasLength(2));
      for (final t in doc.transactions) {
        expect(checkBalance(t.txn).balanced, isTrue);
      }
      expect(
        doc.transactions.last.txn.postings.last.amount.toString(),
        '-5.50 CNY',
      );

      (code, out) = await run(['check', file]);
      expect(code, 0);
      expect(out, contains('2 笔平衡'));
    });

    test('不平衡账本 check 返回 1', () async {
      final file = path('bad.bean');
      File(file).writeAsStringSync(
        '2026-12-04 * "坏交易"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank:ICBC  -30 CNY\n',
      );
      final (code, out) = await run(['check', file]);
      expect(code, 1);
      expect(out, contains('1 笔不平衡'));
    });

    test('complex 交易跳过校验', () async {
      final file = path('complex.bean');
      File(file).writeAsStringSync(
        '2026-12-04 * "股票"\n'
        '  Assets:Stock  10 AAPL {150 USD} @@ 1500 USD\n'
        '  Assets:Bank:ICBC\n',
      );
      final (code, out) = await run(['check', file]);
      expect(code, 0);
      expect(out, contains('1 笔 complex 跳过'));
    });

    test('少于两条 posting 返回 64', () async {
      final (code, _) = await run([
        'add',
        path('x.bean'),
        '--posting',
        'Expenses:Food 35 CNY',
      ]);
      expect(code, 64);
    });

    test('非法币种返回非 0 且不修改账本文件', () async {
      final file = path('main.bean');
      const original = '2026-01-01 open Expenses:Food\n';
      File(file).writeAsStringSync(original);

      final (code, _) = await run([
        'add',
        file,
        '--date',
        '2026-12-04',
        '--posting',
        'Expenses:Food 35 cny',
        '--posting',
        'Assets:Bank',
      ]);
      expect(code, isNot(0));
      expect(File(file).readAsStringSync(), original);
      expect(
        LedgerDocument.parse(File(file).readAsStringSync()).transactions,
        isEmpty,
      );

      // 新文件也不会因非法币种被创建
      final missing = path('missing.bean');
      final (missingCode, _) = await run([
        'add',
        missing,
        '--date',
        '2026-12-04',
        '--posting',
        'Expenses:Food 35 ¥',
        '--posting',
        'Assets:Bank',
      ]);
      expect(missingCode, isNot(0));
      expect(File(missing).existsSync(), isFalse);
    });

    test('默认日期为今天', () async {
      final file = path('today.bean');
      final (code, _) = await run([
        'add',
        file,
        '--narration',
        '午餐',
        '--posting',
        'Expenses:Food 35 CNY',
        '--posting',
        'Assets:Bank:ICBC',
      ]);
      expect(code, 0);
      expect(
        File(file).readAsStringSync(),
        contains(formatDate(DateTime.now())),
      );
    });
  });

  group('quick（错误路径）', () {
    test('缺少文本返回 64', () async {
      final (code, _) = await run(['quick', path('x.bean')]);
      expect(code, 64);
    });

    test('无 open 账户时报错（在 LLM 配置检查之前）', () async {
      final file = path('empty.bean');
      File(file).writeAsStringSync('');
      final (code, _) = await run(['quick', file, '午饭 35 元']);
      expect(code, 1);
    });

    test('脱敏检查失败默认不发送，--yes 也不绕过隐私确认', () async {
      final file = path('quick.bean');
      File(file).writeAsStringSync(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Assets:Bank\n',
      );
      final oldConfig = LlmConfig.configPathOverride;
      final config = path('quick-config.json');
      LlmConfig.configPathOverride = config;
      const LlmConfig(
        baseUrl: 'http://127.0.0.1:1/v1',
        apiKey: '',
        model: 'test-model',
      ).save(path: config);
      addTearDown(() => LlmConfig.configPathOverride = oldConfig);

      final (code, out) = await run(['quick', '--yes', file, '午饭 2 万元']);
      expect(code, 1);
      expect(out, contains('已暂停发送'));
      expect(out, contains('尚未发送给 LLM'));
      expect(out, isNot(contains('无法连接 LLM 服务')));
    });

    test('quick 按 errorLanguage 传递语言并使用英文 prompt 与脱敏输入', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <Map<String, dynamic>>[];
      server.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        requests.add(jsonDecode(body) as Map<String, dynamic>);
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'choices': [
            {
              'message': {
                'content':
                    '{"date":"2026-12-24","narration":"Taxi","postings":['
                    '{"account":"Expenses:Transport","amount":"__MB_AMOUNT_1__",'
                    '"currency":"CNY"},'
                    '{"account":"Assets:Bank","amount":null}]}'
              }
            }
          ],
        }));
        await request.response.close();
      });
      final file = path('quick-en.bean');
      File(file).writeAsStringSync(
        '2026-01-01 open Expenses:Transport\n'
        '2026-01-01 open Assets:Bank\n',
      );
      final oldConfig = LlmConfig.configPathOverride;
      final config = path('quick-en-config.json');
      LlmConfig.configPathOverride = config;
      addTearDown(() => LlmConfig.configPathOverride = oldConfig);
      LlmConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: '',
        model: 'test-model',
      ).save(path: config);

      final (code, out) = await run(
        ['quick', '--yes', file, 'taxi yesterday 12.5'],
        errorLanguage: DataLanguage.en,
      );
      expect(code, 0, reason: out);
      expect(requests, hasLength(1));
      final messages = requests.single['messages'] as List<dynamic>;
      final system = messages[0]['content'] as String;
      expect(system, contains('double-entry bookkeeping (beancount) assistant'));
      expect(system, contains('Current date:'));
      expect(messages[1]['content'], 'taxi yesterday __MB_AMOUNT_1__');
      final ledger = File(file).readAsStringSync();
      expect(ledger, contains('12.5'));
      expect(ledger, contains('Expenses:Transport'));
    });
  });

  group('accounts / txns', () {
    test('账户列表标注关闭，交易列表可读', () async {
      final file = path('book.bean');
      File(file).writeAsStringSync(
        '2026-01-01 open Assets:Bank:ICBC CNY\n'
        '2026-01-01 open Expenses:Old\n'
        '2026-06-01 close Expenses:Old\n'
        '2026-12-04 * "午餐"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank:ICBC  -35 CNY\n',
      );
      var (code, out) = await run(['accounts', file]);
      expect(code, 0);
      expect(out, contains('Assets:Bank:ICBC  CNY'));
      expect(out, contains('Expenses:Old  [已关闭 2026-06-01]'));

      (code, out) = await run(['txns', file]);
      expect(code, 0);
      expect(out, contains('午餐'));
      expect(out, contains('Expenses:Food  35.00 CNY'));
    });
  });
}
