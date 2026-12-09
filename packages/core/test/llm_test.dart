import 'dart:convert';
import 'dart:io';

import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

OpenEntry open(String account, [String? name]) =>
    OpenEntry([''], date: '2026-01-01', account: account, name: name);

final accounts = [
  open('Expenses:Food', '餐饮'),
  open('Assets:Bank', '银行卡'),
  open('Assets:Cash', '现金'),
  open('Income:Salary', '工资'),
];

void main() {
  group('LlmAmountMasker', () {
    test('隐藏金额，保留日期和数量，并可在本地还原', () {
      final masked = LlmAmountMasker.mask('2026-12-09 午饭 35 元，买了 2 杯咖啡');
      expect(masked.hasMaskedAmounts, isTrue);
      expect(masked.text, '2026-12-09 午饭 __MB_AMOUNT_1__ 元，买了 2 杯咖啡');
      expect(masked.text, isNot(contains('35')));
      expect(
        masked.restore('{"amount":"__MB_AMOUNT_1__"}'),
        '{"amount":"35"}',
      );
    });

    test('支持小数、千分位、货币符号与负号', () {
      final masked = LlmAmountMasker.mask('昨天打车12.5，工资 20,000 元，'
          'iPhone17 花了¥ 4,999，退款 -35元');
      expect(masked.text, isNot(contains('12.5')));
      expect(masked.text, isNot(contains('20,000')));
      expect(masked.text, isNot(contains('4,999')));
      expect(masked.text, contains('iPhone17'));
      expect(masked.text, contains('-__MB_AMOUNT_4__元'));
      expect(
        masked.restore('"__MB_AMOUNT_1__" "__MB_AMOUNT_2__" '
            '"__MB_AMOUNT_3__" "-__MB_AMOUNT_4__"'),
        '"12.5" "20000" "4999" "-35"',
      );
    });

    test('日期、时间、数量和型号数字不脱敏', () {
      final masked = LlmAmountMasker.mask(
          '2026/12/9 12:30 买了 2 杯咖啡和 1.5kg 豆子，iPhone17 没花钱');
      expect(masked.hasMaskedAmounts, isFalse);
      expect(masked.text, '2026/12/9 12:30 买了 2 杯咖啡和 1.5kg 豆子，'
          'iPhone17 没花钱');
    });

    test('无单位金额和半角逗号分隔金额也会脱敏', () {
      final masked = LlmAmountMasker.mask('午饭35,打车20.');
      expect(masked.text, '午饭__MB_AMOUNT_1__,打车__MB_AMOUNT_2__.');
      expect(
        masked.restore('"__MB_AMOUNT_1__" "__MB_AMOUNT_2__"'),
        '"35" "20"',
      );
    });
  });

  group('LlmClient.parseDraft', () {
    test('解析合法草稿', () {
      final txn = LlmClient.parseDraft(
        '{"date":"2026-12-03","narration":"午饭","payee":null,'
        '"postings":[{"account":"Expenses:Food","amount":"35","currency":"CNY"},'
        '{"account":"Assets:Bank","amount":null,"currency":"CNY"}]}',
        accounts: accounts,
        currency: 'CNY',
        today: '2026-12-04',
      );
      expect(txn.date, '2026-12-03');
      expect(txn.narration, '午饭');
      expect(txn.postings.first.amount!.number.toPlainString(), '35');
      expect(txn.postings.last.amount, isNull);
      expect(autoBalance(txn).postings.last.amount.toString(), '-35.00 CNY');
    });

    test('容忍 markdown 包裹与缺失日期', () {
      final txn = LlmClient.parseDraft(
        '```json\n{"narration":"工资","postings":['
        '{"account":"Assets:Bank","amount":null},'
        '{"account":"Income:Salary","amount":"-20000"}]}\n```',
        accounts: accounts,
        currency: 'CNY',
        today: '2026-12-04',
      );
      expect(txn.date, '2026-12-04');
      expect(txn.postings.first.amount, isNull);
      expect(txn.postings.first.amount, isNull);
    });

    test('拒绝未 open 的账户', () {
      expect(
        () => LlmClient.parseDraft(
          '{"postings":[{"account":"Expenses:Fake","amount":"1"},'
          '{"account":"Assets:Bank","amount":null}]}',
          accounts: accounts,
          currency: 'CNY',
          today: '2026-12-04',
        ),
        throwsFormatException,
      );
    });

    test('posting 不足两条或无 JSON 时抛错', () {
      expect(
        () => LlmClient.parseDraft('{"postings":[]}',
            accounts: accounts, currency: 'CNY', today: '2026-12-04'),
        throwsFormatException,
      );
      expect(
        () => LlmClient.parseDraft('无法解析',
            accounts: accounts, currency: 'CNY', today: '2026-12-04'),
        throwsFormatException,
      );
    });
  });

  group('LlmClient.parseEntry（mock 服务）', () {
    late HttpServer server;
    late String baseUrl;
    Map<String, dynamic>? lastRequest;
    var responseBody = '';
    var statusCode = 200;

    setUp(() async {
      lastRequest = null;
      responseBody = '';
      statusCode = 200;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUrl = 'http://127.0.0.1:${server.port}/v1';
      server.listen((request) async {
        lastRequest =
            jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>;
        request.response.statusCode = statusCode;
        request.response.headers.contentType = ContentType.json;
        request.response.write(responseBody);
        await request.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    test('端到端：发送账户列表并解析响应', () async {
      responseBody = jsonEncode({
        'choices': [
          {
            'message': {
              'content': '{"date":"2026-12-04","narration":"午饭","postings":['
                  '{"account":"Expenses:Food","amount":"__MB_AMOUNT_1__"},'
                  '{"account":"Assets:Bank","amount":null}]}'
            }
          }
        ]
      });
      final client = LlmClient(
          LlmConfig(baseUrl: baseUrl, apiKey: 'secret', model: 'test-model'));
      final txn = await client.parseEntry('午饭 35 元',
          accounts: accounts, now: DateTime(2026, 12, 4));
      expect(txn.narration, '午饭');
      expect(txn.postings.first.account, 'Expenses:Food');
      expect(txn.postings.first.amount!.number.toPlainString(), '35');
      // 请求内容校验：模型名、账户列表、当前日期，原始金额不发送
      expect(lastRequest!['model'], 'test-model');
      final system = lastRequest!['messages'][0]['content'] as String;
      expect(system, contains('Expenses:Food'));
      expect(system, contains('别名：餐饮'));
      expect(system, contains('2026-12-04'));
      expect(system, contains('__MB_AMOUNT_N__'));
      expect(lastRequest!['messages'][1]['content'],
          '午饭 __MB_AMOUNT_1__ 元');
      expect(lastRequest!['messages'][1]['content'] as String,
          isNot(contains('35')));
    });

    test('显式关闭脱敏时发送原文', () async {
      responseBody = jsonEncode({
        'choices': [
          {
            'message': {
              'content': '{"date":"2026-12-04","narration":"午饭","postings":['
                  '{"account":"Expenses:Food","amount":"35"},'
                  '{"account":"Assets:Bank","amount":null}]}'
            }
          }
        ]
      });
      final client = LlmClient(LlmConfig(
          baseUrl: baseUrl,
          apiKey: '',
          model: 'm',
          maskAmounts: false));
      await client.parseEntry('午饭 35 元', accounts: accounts);
      expect(lastRequest!['messages'][1]['content'], '午饭 35 元');
      final system = lastRequest!['messages'][0]['content'] as String;
      expect(system, isNot(contains('__MB_AMOUNT_N__')));
    });

    test('默认扣款账户注入 prompt', () async {
      responseBody = jsonEncode({
        'choices': [
          {
            'message': {
              'content': '{"date":"2026-12-04","narration":"午饭","postings":['
                  '{"account":"Expenses:Food","amount":"__MB_AMOUNT_1__"},'
                  '{"account":"Assets:Cash","amount":null}]}'
            }
          }
        ]
      });
      final client = LlmClient(LlmConfig(
          baseUrl: baseUrl,
          apiKey: '',
          model: 'm',
          defaultPaymentAccount: 'Assets:Cash'));
      await client.parseEntry('午饭 35 元', accounts: accounts);
      final system = lastRequest!['messages'][0]['content'] as String;
      expect(system, contains('默认扣款账户：Assets:Cash'));
      expect(system, contains('优先于默认扣款账户'));
    });

    test('非 200 响应抛 StateError', () async {
      statusCode = 500;
      responseBody = '{"error":"boom"}';
      final client = LlmClient(
          LlmConfig(baseUrl: baseUrl, apiKey: '', model: 'm'));
      expect(
        () => client.parseEntry('x', accounts: accounts),
        throwsStateError,
      );
    });

    test('启用日志时记录请求与响应，且不含 apiKey', () async {
      responseBody = jsonEncode({
        'choices': [
          {
            'message': {
              'content': '{"date":"2026-12-04","narration":"午饭","postings":['
                  '{"account":"Expenses:Food","amount":"__MB_AMOUNT_1__"},'
                  '{"account":"Assets:Bank","amount":null}]}'
            }
          }
        ]
      });
      final tmp = Directory.systemTemp.createTempSync('llm_log_test');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final logger = AppLogger(enabled: true, directory: tmp.path);
      final client = LlmClient(
        LlmConfig(
            baseUrl: baseUrl, apiKey: 'super-secret', model: 'test-model'),
        logger: logger,
      );
      await client.parseEntry('午饭 35 元', accounts: accounts,
          now: DateTime(2026, 12, 4));

      final file = tmp.listSync().whereType<File>().single;
      final text = file.readAsStringSync();
      expect(text, contains('llm.request'));
      expect(text, contains('llm.response'));
      expect(text, contains('llm.draft'));
      expect(text, contains('午饭 __MB_AMOUNT_1__ 元'));
      expect(text, isNot(contains('午饭 35 元')));
      expect(text, contains('Expenses:Food'));
      expect(text, isNot(contains('super-secret')));
    });
  });

  group('LlmConfig', () {
    test('save/load 往返', () {
      final tmp = Directory.systemTemp.createTempSync('llm_cfg_test');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final path = '${tmp.path}/config.json';
      const LlmConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-test',
        model: 'gpt-x',
        defaultPaymentAccount: 'Assets:Cash',
        maskAmounts: false,
      ).save(path: path);
      final loaded = LlmConfig.load(path: path);
      expect(loaded, isNotNull);
      expect(loaded!.baseUrl, 'https://api.example.com/v1');
      expect(loaded.apiKey, 'sk-test');
      expect(loaded.model, 'gpt-x');
      expect(loaded.defaultPaymentAccount, 'Assets:Cash');
      expect(loaded.maskAmounts, isFalse);
    });

    test('金额脱敏默认开启，旧配置缺省时也开启', () {
      const config = LlmConfig(baseUrl: 'https://x/v1', apiKey: '', model: 'm');
      expect(config.maskAmounts, isTrue);
      final loaded = LlmConfig.fromJson(const {
        'baseUrl': 'https://x/v1',
        'model': 'm',
      });
      expect(loaded.maskAmounts, isTrue);
    });

    test('无配置返回 null', () {
      final tmp = Directory.systemTemp.createTempSync('llm_cfg_empty');
      addTearDown(() => tmp.deleteSync(recursive: true));
      // 环境变量若存在会影响本用例，仅验证文件缺失时的行为
      final loaded = LlmConfig.load(path: '${tmp.path}/none.json');
      expect(loaded == null || loaded.isConfigured, isTrue);
    });
  });
}
