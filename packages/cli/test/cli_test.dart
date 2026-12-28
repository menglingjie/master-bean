import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:master_bean_cli/runner.dart';
import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

/// 运行 CLI 并捕获 stdout/stderr，返回退出码与两路输出。
Future<({int code, String out, String err})> runCli(
  List<String> args, {
  DataLanguage? errorLanguage,
  Map<String, String> environment = const {},
  String? configPath,
  String? platformLocale = 'zh_CN.UTF-8',
}) async {
  final outBuf = StringBuffer();
  final errBuf = StringBuffer();
  final code = await runZoned(
    () => runMbean(
      args,
      errorLanguage: errorLanguage,
      environment: environment,
      configPath: configPath,
      platformLocale: platformLocale,
      errorOutput: errBuf,
    ),
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) => outBuf.writeln(line),
    ),
  );
  return (code: code, out: outBuf.toString(), err: errBuf.toString());
}

/// 运行 CLI 并捕获 stdout，返回 (退出码, 输出)。
Future<(int, String)> run(
  List<String> args, {
  DataLanguage? errorLanguage,
}) async {
  final result = await runCli(args, errorLanguage: errorLanguage);
  return (result.code, result.out);
}

void main() {
  late Directory tmp;
  late String? previousConfigPath;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mbean_test');
    previousConfigPath = LocaleConfig.configPathOverride;
    LocaleConfig.configPathOverride = '${tmp.path}/config.json';
  });
  tearDown(() {
    LocaleConfig.configPathOverride = previousConfigPath;
    tmp.deleteSync(recursive: true);
  });

  String path(String name) => '${tmp.path}/$name';

  group('parsePostingArg', () {
    test('带金额 / 留空 / 非法', () {
      final p = parsePostingArg('Expenses:Food 35.00 CNY');
      expect(p.account, 'Expenses:Food');
      expect(p.amount!.toString(), '35.00 CNY');
      expect(parsePostingArg('Assets:Bank').amount, isNull);
      expect(parsePostingArg('  Expenses:Food   35   CNY  ').amount.toString(),
          '35.00 CNY');
      expect(() => parsePostingArg('Assets:Bank 35'), throwsFormatException);
      expect(() => parsePostingArg('Assets:Bank 35 CNY extra'),
          throwsFormatException);
      expect(() => parsePostingArg(''), throwsFormatException);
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

    test('非法日期或非法账户不修改已有文件也不创建新文件', () async {
      final file = path('existing.bean');
      const original = '2026-01-01 open Expenses:Food\n';
      File(file).writeAsStringSync(original);
      var result = await runCli([
        'add',
        file,
        '--date',
        '2026-02-30',
        '--posting',
        'Expenses:Food 35 CNY',
        '--posting',
        'Assets:Bank',
      ]);
      expect(result.code, 64);
      expect(result.err, contains('非法日期'));
      expect(File(file).readAsStringSync(), original);

      result = await runCli([
        'add',
        file,
        '--date',
        '2026-02-03',
        '--posting',
        'Foo:Bar 35 CNY',
        '--posting',
        'Assets:Bank',
      ]);
      expect(result.code, 64);
      expect(result.err, contains('非法账户'));
      expect(File(file).readAsStringSync(), original);

      final missing = path('missing-invalid.bean');
      result = await runCli([
        'add',
        missing,
        '--date',
        '2026-02-03',
        '--posting',
        'Expenses:Food 35 CNY',
        '--posting',
        'Foo:Bar',
      ]);
      expect(result.code, 64);
      expect(File(missing).existsSync(), isFalse);
    });

    test('不平衡且无法自动补齐的新交易返回非 0 且不写文件', () async {
      final file = path('unbalanced.bean');
      const original = '2026-01-01 open Expenses:Food\n';
      File(file).writeAsStringSync(original);
      final result = await runCli([
        'add',
        file,
        '--date',
        '2026-02-03',
        '--posting',
        'Expenses:Food 35 CNY',
        '--posting',
        'Assets:Bank -30 CNY',
      ]);
      expect(result.code, isNot(0));
      expect(result.err, contains('自动平衡'));
      expect(File(file).readAsStringSync(), original);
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
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content':
                      '{"date":"2026-12-24","narration":"Taxi","postings":['
                      '{"account":"Expenses:Transport","amount":"__MB_AMOUNT_1__",'
                      '"currency":"CNY"},'
                      '{"account":"Assets:Bank","amount":null}]}',
                },
              },
            ],
          }),
        );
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

      final (code, out) = await run([
        'quick',
        '--yes',
        file,
        'taxi yesterday 12.5',
      ], errorLanguage: DataLanguage.en);
      expect(code, 0, reason: out);
      expect(requests, hasLength(1));
      final messages = requests.single['messages'] as List<dynamic>;
      final system = messages[0]['content'] as String;
      expect(
        system,
        contains('double-entry bookkeeping (beancount) assistant'),
      );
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

  group('语言解析（中英文切换）', () {
    test('默认中文（未配置 locale 时不依赖宿主语言）', () async {
      final missingConfig = path('no-config.json');
      final result = await runCli(
        ['help'],
        configPath: missingConfig,
        platformLocale: 'en_US.UTF-8',
      );
      expect(result.code, 0);
      expect(result.out, contains('MasterBean 命令行记账'));
      expect(result.out, contains('列出账本中 open 的账户'));
      expect(result.out, isNot(contains('List open accounts')));
    });

    test('配置 locale=zh/en 与 system 解析', () async {
      final configPath = path('locale.json');
      LocaleConfig(language: LocaleConfig.english).save(path: configPath);
      var result = await runCli(['help'], configPath: configPath);
      expect(result.code, 0);
      expect(result.out, contains('List open accounts in the ledger'));
      expect(result.out, isNot(contains('列出账本中 open 的账户')));

      // 中文配置优先于宿主的英文 locale。
      LocaleConfig(language: LocaleConfig.chinese).save(path: configPath);
      result = await runCli(
        ['help'],
        configPath: configPath,
        platformLocale: 'en_US.UTF-8',
      );
      expect(result.out, contains('列出账本中 open 的账户'));

      // system 跟随系统语言，既非中文也非英文时回退中文。
      LocaleConfig(language: LocaleConfig.system).save(path: configPath);
      expect(
        resolveCliLanguage(
          const [],
          environment: const {},
          configPath: configPath,
          platformLocale: 'en_US.UTF-8',
        ).language,
        DataLanguage.en,
      );
      expect(
        resolveCliLanguage(
          const [],
          environment: const {},
          configPath: configPath,
          platformLocale: 'fr_FR.UTF-8',
        ).language,
        DataLanguage.zh,
      );
      expect(
        parseCliLanguageValue('system', platformLocale: 'fr_FR'),
        DataLanguage.zh,
      );
      expect(parseCliLanguageValue('en-US'), DataLanguage.en);
      expect(parseCliLanguageValue('zh-CN'), DataLanguage.zh);
      expect(parseCliLanguageValue('fr'), isNull);
    });

    test('环境变量覆盖配置，--lang 覆盖环境变量与配置', () async {
      final configPath = path('precedence.json');
      LocaleConfig(language: LocaleConfig.chinese).save(path: configPath);
      var result = await runCli(
        ['help'],
        configPath: configPath,
        environment: const {'MBEAN_LANG': 'en'},
      );
      expect(result.out, contains('List open accounts in the ledger'));

      LocaleConfig(language: LocaleConfig.english).save(path: configPath);
      result = await runCli(
        ['help'],
        configPath: configPath,
        environment: const {'MBEAN_LANG': 'zh'},
      );
      expect(result.out, contains('列出账本中 open 的账户'));

      result = await runCli(
        ['--lang', 'en', 'help'],
        configPath: configPath,
        environment: const {'MBEAN_LANG': 'zh'},
      );
      expect(result.out, contains('List open accounts in the ledger'));

      result = await runCli(
        ['--lang=zh', 'help'],
        configPath: configPath,
        environment: const {'MBEAN_LANG': 'en'},
      );
      expect(result.out, contains('列出账本中 open 的账户'));

      result = await runCli(
        ['--lang', 'system', 'help'],
        configPath: configPath,
        environment: const {},
        platformLocale: 'en_US.UTF-8',
      );
      expect(result.out, contains('List open accounts in the ledger'));
    });

    test('显式 errorLanguage 参数保持兼容', () async {
      final configPath = path('legacy.json');
      LocaleConfig(language: LocaleConfig.chinese).save(path: configPath);
      final result = await runCli(
        ['help'],
        configPath: configPath,
        errorLanguage: DataLanguage.en,
      );
      expect(result.out, contains('List open accounts in the ledger'));
    });

    test('非法 --lang / MBEAN_LANG 返回 64 且不写文件', () async {
      final file = path('invalid-lang.bean');
      var result = await runCli([
        '--lang',
        'fr',
        'add',
        file,
        '--posting',
        'Expenses:Food 35 CNY',
        '--posting',
        'Assets:Bank',
      ]);
      expect(result.code, 64);
      expect(result.err, contains('无效的 --lang 值：fr'));
      expect(result.out, isEmpty);
      expect(File(file).existsSync(), isFalse);

      // 回退语言由更低优先级决定：环境变量为英文时英文报错。
      result = await runCli(
        [
          '--lang',
          'fr',
          'add',
          file,
          '--posting',
          'Expenses:Food 35 CNY',
          '--posting',
          'Assets:Bank',
        ],
        environment: const {'MBEAN_LANG': 'en'},
      );
      expect(result.code, 64);
      expect(result.err, contains('Invalid --lang value: fr'));
      expect(File(file).existsSync(), isFalse);

      result = await runCli(const ['--lang']);
      expect(result.code, 64);
      expect(result.err, contains('--lang 缺少参数值'));

      result = await runCli(['help'], environment: const {'MBEAN_LANG': 'fr'});
      expect(result.code, 64);
      expect(result.err, contains('无效的 MBEAN_LANG 值：fr'));
    });
  });

  group('英文输出', () {
    test('help 与命令说明/选项帮助为英文', () async {
      var result = await runCli(['--lang', 'en', 'help']);
      expect(result.code, 0);
      expect(result.out, contains('MasterBean command-line bookkeeping'));
      expect(result.out, contains('List open accounts in the ledger'));
      expect(result.out, contains('List transactions in the ledger'));
      expect(result.out, contains('Append a transaction'));
      expect(result.out, contains('Quick entry (LLM)'));
      expect(result.out, contains('Check double-entry balance'));
      expect(result.out, contains('--lang'));
      expect(result.out, contains('Output language: zh, en, or system'));
      expect(result.out, isNot(contains('列出账本中 open 的账户')));

      result = await runCli(['--lang', 'en', 'help', 'add']);
      expect(result.code, 0);
      expect(result.out, contains('Transaction date YYYY-MM-DD'));
      expect(result.out, contains('Payee/merchant'));
      expect(result.out, contains('Narration'));
      expect(result.out, contains('leave amount empty to auto-balance'));
      expect(result.out, isNot(contains('交易日期')));

      result = await runCli(['--lang', 'en', 'quick', '--help']);
      expect(result.code, 0);
      expect(result.out, contains('Skip confirmation and post immediately'));
      expect(result.out, contains('privacy risk'));
    });

    test('accounts / txns 输出英文并保持中文默认', () async {
      final file = path('en-book.bean');
      File(file).writeAsStringSync(
        '2026-01-01 open Assets:Bank:ICBC CNY\n'
        '2026-01-01 open Expenses:Old\n'
        '2026-01-01 open Expenses:Food\n'
        '2026-06-01 close Expenses:Old\n'
        '2026-12-04 * "Lunch"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank:ICBC  -35 CNY\n'
        '2026-12-05 * "Stock"\n'
        '  Assets:Stock  10 AAPL {150 USD} @@ 1500 USD\n'
        '  Assets:Bank:ICBC\n',
      );
      var result = await runCli(['--lang', 'en', 'accounts', file]);
      expect(result.code, 0);
      expect(result.out, contains('Assets:Bank:ICBC  CNY'));
      expect(result.out, contains('Expenses:Old  [closed 2026-06-01]'));
      expect(result.out, isNot(contains('已关闭')));

      result = await runCli(['--lang', 'en', 'txns', file]);
      expect(result.code, 0);
      expect(result.out, contains('Lunch'));
      expect(result.out, contains('[complex, balance check skipped]'));
      expect(result.out, isNot(contains('跳过校验')));

      final empty = path('empty-book.bean');
      File(empty).writeAsStringSync('');
      result = await runCli(['--lang', 'en', 'accounts', empty]);
      expect(result.code, 0);
      expect(result.out, contains('(no accounts)'));
      result = await runCli(['--lang', 'en', 'txns', empty]);
      expect(result.code, 0);
      expect(result.out, contains('(no transactions)'));

      // 中文默认输出保持原样。
      result = await runCli(['accounts', file]);
      expect(result.out, contains('Expenses:Old  [已关闭 2026-06-01]'));
      result = await runCli(['txns', file]);
      expect(result.out, contains('[complex，跳过校验]'));
    });

    test('add 与 check 反馈为英文，退出码不变', () async {
      final file = path('en-add.bean');
      var result = await runCli([
        '--lang',
        'en',
        'add',
        file,
        '--date',
        '2026-12-04',
        '--payee',
        'Cafe',
        '--narration',
        'Lunch',
        '--posting',
        'Expenses:Food 35 CNY',
        '--posting',
        'Assets:Bank:ICBC',
      ]);
      expect(result.code, 0);
      expect(result.out, contains('Created ledger: $file'));
      expect(result.out, contains('2026-12-04 * "Cafe" "Lunch"'));

      result = await runCli([
        '--lang',
        'en',
        'add',
        file,
        '--date',
        '2026-12-05',
        '--narration',
        'Metro',
        '--posting',
        'Expenses:Transport 5.5 CNY',
        '--posting',
        'Assets:Bank:ICBC',
      ]);
      expect(result.code, 0);
      expect(result.out, contains('Appended: $file'));

      result = await runCli(['--lang', 'en', 'check', file]);
      expect(result.code, 0);
      expect(result.out, contains('2 transactions: 2 balanced'));

      final bad = path('en-bad.bean');
      File(bad).writeAsStringSync(
        '2026-12-04 * "Bad"\n'
        '  Expenses:Food  35.00 CNY\n'
        '  Assets:Bank:ICBC  -30 CNY\n',
      );
      result = await runCli(['--lang', 'en', 'check', bad]);
      expect(result.code, 1);
      expect(result.out, contains('Unbalanced:'));
      expect(result.out, contains('Difference:'));
      expect(result.out, contains('1 unbalanced'));
    });

    test('错误输出本地化：文件不存在/格式错误/参数错误', () async {
      final missing = path('missing.bean');
      var result = await runCli(['--lang', 'en', 'accounts', missing]);
      expect(result.code, 66);
      expect(result.err, contains('File not found: $missing'));
      expect(result.err, isNot(contains('文件不存在')));

      final zhMissing = await runCli(['accounts', missing]);
      expect(zhMissing.code, 66);
      expect(zhMissing.err, contains('文件不存在: $missing'));

      final formatFile = path('format.bean');
      result = await runCli([
        '--lang',
        'en',
        'add',
        formatFile,
        '--posting',
        'Expenses:Food 35',
        '--posting',
        'Assets:Bank',
      ]);
      expect(result.code, 64);
      expect(result.err, contains('Format error:'));
      expect(result.err, contains('posting must be'));
      expect(File(formatFile).existsSync(), isFalse);

      final argFile = path('arg.bean');
      result = await runCli([
        '--lang',
        'en',
        'add',
        argFile,
        '--date',
        '2026-13-40',
        '--posting',
        'Expenses:Food 35 CNY',
        '--posting',
        'Assets:Bank',
      ]);
      expect(result.code, 64);
      expect(
        result.err,
        contains('Invalid argument: Invalid date: 2026-13-40'),
      );
      expect(File(argFile).existsSync(), isFalse);

      result = await runCli(['--lang', 'en', 'add', argFile]);
      expect(result.code, 64);
      expect(
        result.err,
        contains('At least two --posting values are required'),
      );
      result = await runCli(['--lang', 'en', 'accounts']);
      expect(result.code, 64);
      expect(result.err, contains('Ledger file path is required'));
    });

    test('quick 错误输出英文：无 open 账户 / LLM 未配置 / 脱敏暂停', () async {
      final empty = path('quick-empty.bean');
      File(empty).writeAsStringSync('');
      var result = await runCli(['--lang', 'en', 'quick', empty, 'lunch 35']);
      expect(result.code, 1);
      expect(result.err, contains('No open accounts in the ledger'));
      expect(result.err, isNot(contains('账本中没有 open 账户')));

      final file = path('quick-en-errors.bean');
      File(file).writeAsStringSync(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Assets:Bank\n',
      );
      final oldConfig = LlmConfig.configPathOverride;
      final configPath = path('missing-llm.json');
      LlmConfig.configPathOverride = configPath;
      addTearDown(() => LlmConfig.configPathOverride = oldConfig);

      result = await runCli(['--lang', 'en', 'quick', file, 'lunch 35']);
      expect(result.code, 1);
      expect(result.err, contains('LLM is not configured'));
      expect(result.err, isNot(contains('未配置 LLM')));

      LlmConfig(
        baseUrl: 'http://127.0.0.1:1/v1',
        apiKey: '',
        model: 'test-model',
      ).save(path: configPath);
      result = await runCli([
        '--lang',
        'en',
        'quick',
        '--yes',
        file,
        'salary 2k',
      ]);
      expect(result.code, 1);
      expect(result.out, contains('Paused:'));
      expect(result.out, contains('masked safely'));
      expect(result.out, contains('has not been sent to the LLM'));
      expect(result.out, contains('not supported'));
      expect(result.out, isNot(contains('已暂停发送')));
      expect(result.out, isNot(contains('尚未发送给 LLM')));
      expect(result.out, isNot(contains('Cannot connect to LLM service')));
    });

    test('quick 按配置语言切换英文 prompt、草稿与入账反馈', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <Map<String, dynamic>>[];
      server.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        requests.add(jsonDecode(body) as Map<String, dynamic>);
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content':
                      '{"date":"2026-12-24","narration":"Taxi ride","postings":['
                      '{"account":"Expenses:Taxi","amount":"__MB_AMOUNT_1__",'
                      '"currency":"CNY"},'
                      '{"account":"Assets:Bank","amount":null}],'
                      '"newAccount":{"account":"Expenses:Taxi",'
                      '"name":"Taxi","currency":"CNY"}}',
                },
              },
            ],
          }),
        );
        await request.response.close();
      });
      final file = path('quick-en-success.bean');
      File(file).writeAsStringSync(
        '2026-01-01 open Expenses:Transport\n'
        '2026-01-01 open Assets:Bank\n',
      );
      final oldConfig = LlmConfig.configPathOverride;
      final configPath = path('quick-en-success-config.json');
      LlmConfig.configPathOverride = configPath;
      addTearDown(() => LlmConfig.configPathOverride = oldConfig);
      LlmConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: '',
        model: 'test-model',
      ).save(path: configPath);
      LocaleConfig(language: LocaleConfig.english).save(path: configPath);

      final result = await runCli([
        'quick',
        '--yes',
        file,
        'taxi yesterday 12.5',
      ]);
      expect(result.code, 0, reason: result.err + result.out);
      expect(requests, hasLength(1));
      final messages = requests.single['messages'] as List<dynamic>;
      final system = messages[0]['content'] as String;
      expect(
        system,
        contains('double-entry bookkeeping (beancount) assistant'),
      );
      expect(messages[1]['content'], 'taxi yesterday __MB_AMOUNT_1__');
      expect(result.out, contains('Draft (not posted):'));
      expect(result.out, contains('Taxi ride'));
      expect(result.out, contains('(auto-balance)'));
      expect(
        result.out,
        contains('Suggested new account: Expenses:Taxi (Taxi) CNY'),
      );
      expect(result.out, contains('Posted: $file'));
      expect(result.out, isNot(contains('草稿（未入账）')));
      expect(result.out, isNot(contains('建议新增账户')));
      expect(result.out, isNot(contains('已入账')));
      final ledger = File(file).readAsStringSync();
      expect(ledger, contains('open Expenses:Taxi CNY'));
      expect(ledger, contains('name: "Taxi"'));
      expect(ledger, contains('12.5'));
    });

    test('quick 中文默认草稿与入账反馈保持原样', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        await utf8.decoder.bind(request).join();
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content':
                      '{"date":"2026-12-24","narration":"午饭","postings":['
                      '{"account":"Expenses:Food","amount":"__MB_AMOUNT_1__",'
                      '"currency":"CNY"},'
                      '{"account":"Assets:Bank","amount":null}]}',
                },
              },
            ],
          }),
        );
        await request.response.close();
      });
      final file = path('quick-zh-success.bean');
      File(file).writeAsStringSync(
        '2026-01-01 open Expenses:Food\n'
        '2026-01-01 open Assets:Bank\n',
      );
      final oldConfig = LlmConfig.configPathOverride;
      final configPath = path('quick-zh-success-config.json');
      LlmConfig.configPathOverride = configPath;
      addTearDown(() => LlmConfig.configPathOverride = oldConfig);
      LlmConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: '',
        model: 'test-model',
      ).save(path: configPath);

      final result = await runCli(['quick', '--yes', file, '午饭 12.5']);
      expect(result.code, 0, reason: result.err + result.out);
      expect(result.out, contains('草稿（未入账）：'));
      expect(result.out, contains('（自动平衡）'));
      expect(result.out, contains('已入账: $file'));
      expect(result.out, isNot(contains('Draft (not posted)')));
    });
  });
  group('accounts / txns 边界', () {
    test('空账本输出空提示', () async {
      final file = path('empty.bean');
      File(file).writeAsStringSync('');
      var (code, out) = await run(['accounts', file]);
      expect(code, 0);
      expect(out, contains('（无账户）'));
      (code, out) = await run(['txns', file]);
      expect(code, 0);
      expect(out, contains('（无交易）'));
      (code, out) = await run(['check', file]);
      expect(code, 0);
      expect(out, contains('共 0 笔交易'));
    });

    test('缺少参数、未知命令与文件不存在返回明确退出码', () async {
      var result = await runCli(['accounts']);
      expect(result.code, 64);
      expect(result.err, contains('需要指定账本文件路径'));
      result = await runCli(['not-a-command']);
      expect(result.code, 64);
      result = await runCli(['accounts', path('missing.bean')]);
      expect(result.code, 66);
      expect(result.err, contains('文件不存在'));
      result = await runCli(['check', path('missing.bean')]);
      expect(result.code, 66);
    });

    test('英文错误语言下格式错误前缀为英文', () async {
      final result = await runCli(
        ['add', path('bad.bean'), '--posting', 'Expenses:Food 35 cny'],
        errorLanguage: DataLanguage.en,
      );
      expect(result.code, 64);
      expect(result.err, contains('Format error'));
      expect(result.err, contains('Invalid amount currency'));
    });
  });

  group('quick（更多成功与失败路径）', () {
    test('脱敏失败时 --allow-unmasked 发送完整原文并入账', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <Map<String, dynamic>>[];
      server.listen((request) async {
        requests.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content':
                      '{"date":"2026-12-24","narration":"工资","postings":['
                      '{"account":"Assets:Bank","amount":"20000","currency":"CNY"},'
                      '{"account":"Income:Salary","amount":null}]}',
                },
              },
            ],
          }),
        );
        await request.response.close();
      });
      final file = path('quick-unmasked.bean');
      File(file).writeAsStringSync(
        '2026-01-01 open Assets:Bank\n'
        '2026-01-01 open Income:Salary\n',
      );
      final oldConfig = LlmConfig.configPathOverride;
      final config = path('quick-unmasked-config.json');
      LlmConfig.configPathOverride = config;
      addTearDown(() => LlmConfig.configPathOverride = oldConfig);
      LlmConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: '',
        model: 'test-model',
      ).save(path: config);

      final result = await runCli([
        'quick',
        '--yes',
        '--allow-unmasked',
        file,
        '工资 2 万元',
      ]);
      expect(result.code, 0, reason: result.err + result.out);
      expect(requests, hasLength(1));
      final messages = requests.single['messages'] as List<dynamic>;
      expect(messages.last['content'], '工资 2 万元');
      expect(result.out, contains('--allow-unmasked'));
      final ledger = File(file).readAsStringSync();
      expect(ledger, contains('Income:Salary'));
      expect(ledger, contains('20000.00 CNY'));
    });

    test('建议新增账户时写入 open 指令并保留别名与币种', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        await utf8.decoder.bind(request).join();
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content':
                      '{"date":"2026-12-24","narration":"买猫粮","postings":['
                      '{"account":"Expenses:Pets","amount":"100","currency":"USD"},'
                      '{"account":"Assets:Bank","amount":null}],'
                      '"newAccount":{"account":"Expenses:Pets","name":"宠物","currency":"USD"}}',
                },
              },
            ],
          }),
        );
        await request.response.close();
      });
      final file = path('quick-new-account.bean');
      File(file).writeAsStringSync('2026-01-01 open Assets:Bank\n');
      final oldConfig = LlmConfig.configPathOverride;
      final config = path('quick-new-account-config.json');
      LlmConfig.configPathOverride = config;
      addTearDown(() => LlmConfig.configPathOverride = oldConfig);
      LlmConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: '',
        model: 'test-model',
      ).save(path: config);

      final result = await runCli([
        'quick',
        '--yes',
        file,
        '买猫粮 100 美元',
      ]);
      expect(result.code, 0, reason: result.err + result.out);
      expect(result.out, contains('建议新增账户：Expenses:Pets（宠物） USD'));
      final doc = LedgerDocument.parse(File(file).readAsStringSync());
      final pets = doc.openDirectives
          .firstWhere((entry) => entry.account == 'Expenses:Pets');
      expect(pets.name, '宠物');
      expect(pets.currencies, ['USD']);
      expect(doc.transactions.single.txn.postings.first.account, 'Expenses:Pets');
      expect(checkBalance(doc.transactions.single.txn).balanced, isTrue);
    });

    test('LLM 服务返回错误时退出码为 1 且账本文件不变', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <Map<String, dynamic>>[];
      server.listen((request) async {
        requests.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        request.response.statusCode = 500;
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"error":"boom"}');
        await request.response.close();
      });
      final file = path('quick-error.bean');
      const original =
          '2026-01-01 open Expenses:Food\n'
          '2026-01-01 open Assets:Bank\n';
      File(file).writeAsStringSync(original);
      final oldConfig = LlmConfig.configPathOverride;
      final config = path('quick-error-config.json');
      LlmConfig.configPathOverride = config;
      addTearDown(() => LlmConfig.configPathOverride = oldConfig);
      LlmConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: '',
        model: 'test-model',
      ).save(path: config);

      final result = await runCli(['quick', '--yes', file, '午饭 35 元']);
      expect(result.code, 1);
      expect(result.err, contains('LLM 请求失败'));
      expect(requests, hasLength(1));
      expect(File(file).readAsStringSync(), original);
    });
  });
}
