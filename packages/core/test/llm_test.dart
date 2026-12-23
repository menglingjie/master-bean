import 'dart:convert';
import 'dart:io';

import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

OpenEntry open(String account, [String? name]) =>
    OpenEntry([''], date: '2026-01-01', account: account, name: name);

Map<String, String> _headersOf(HttpHeaders headers) {
  final result = <String, String>{};
  headers.forEach((name, values) {
    result[name.toLowerCase()] = values.join(',');
  });
  return result;
}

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

    test('不支持的数量级和子单位不会被部分替换', () {
      final cases = {
        '工资 2 万元': '2万',
        '房贷 200 万': '200万',
        '公交 3 分钱': '分钱',
        '晚餐 5 角': '角',
        '工资 1,00,000 元': '1,00,000',
        '午饭35,00元': '35,00',
        '收入 1e3 元': '1e3',
        '工资 2k': 'k',
      };
      for (final entry in cases.entries) {
        final masked = LlmAmountMasker.mask(entry.key);
        expect(masked.hasIssues, isTrue, reason: entry.key);
        expect(masked.hasMaskedAmounts, isFalse, reason: entry.key);
        expect(masked.text, entry.key, reason: '无法安全处理时不应留下部分占位符：${entry.key}');
        expect(
          masked.issues.any((issue) => issue.snippet.contains(entry.value)),
          isTrue,
          reason: '应指出具体片段：${entry.key}',
        );
      }
    });

    test('数量级数量、时间和正常金额不误报', () {
      for (final input in [
        '2 杯咖啡',
        '2 万人',
        '2 万台',
        '2 万公里',
        '12点30分',
        '30分钟',
        '2026年12月9日',
      ]) {
        final masked = LlmAmountMasker.mask(input);
        expect(masked.hasIssues, isFalse, reason: input);
      }
      final normal = LlmAmountMasker.mask('2026-12-09 12:30 2杯咖啡 35元');
      expect(normal.hasIssues, isFalse);
      expect(normal.text, '2026-12-09 12:30 2杯咖啡 __MB_AMOUNT_1__元');
    });

    test('货币语境下没有阿拉伯数字时也需要确认', () {
      final masked = LlmAmountMasker.mask('午饭三十五元');
      expect(masked.hasIssues, isTrue);
      expect(masked.hasMaskedAmounts, isFalse);

      final chineseMagnitude = LlmAmountMasker.mask('工资两万');
      expect(chineseMagnitude.hasIssues, isTrue);
      expect(chineseMagnitude.hasMaskedAmounts, isFalse);
    });

    test('混合输入中的中文金额也会触发暂停', () {
      final masked = LlmAmountMasker.mask('咖啡 35 元，午饭三十五元');
      expect(masked.hasIssues, isTrue);
      expect(masked.hasMaskedAmounts, isTrue);
      expect(masked.text, contains('__MB_AMOUNT_1__'));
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

    test('拒绝非法日历日期', () {
      for (final date in ['2026-02-30', '2026-13-01', '2026-00-10']) {
        expect(
          () => LlmClient.parseDraft(
            '{"date":"$date","postings":['
            '{"account":"Expenses:Food","amount":"35"},'
            '{"account":"Assets:Bank","amount":null}]}',
            accounts: accounts,
            currency: 'CNY',
            today: '2026-12-04',
          ),
          throwsFormatException,
        );
      }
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

    test('拒绝非法 posting 金额币种并指出账户与币种', () {
      for (final currency in ['cny', '', '¥']) {
        expect(
          () => LlmClient.parseDraft(
            '{"postings":[{"account":"Expenses:Food","amount":"35",'
            '"currency":"$currency"},'
            '{"account":"Assets:Bank","amount":null,"currency":"CNY"}]}',
            accounts: accounts,
            currency: 'CNY',
            today: '2026-12-04',
          ),
          throwsA(
            isA<FormatException>().having(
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

    test('newAccount 建议允许 posting 引用并原样返回建议信息', () {
      final draft = LlmClient.parseDraftDetailed(
        '{"date":"2026-12-03","narration":"买猫粮","postings":['
        '{"account":"Expenses:Pets","amount":"100","currency":"CNY"},'
        '{"account":"Assets:Bank","amount":null}],'
        '"newAccount":{"account":"Expenses:Pets","name":"宠物","currency":"CNY"}}',
        accounts: accounts,
        currency: 'CNY',
        today: '2026-12-04',
      );
      expect(draft.transaction.narration, '买猫粮');
      expect(draft.transaction.postings.first.account, 'Expenses:Pets');
      expect(draft.newAccount, isNotNull);
      expect(draft.newAccount!.account, 'Expenses:Pets');
      expect(draft.newAccount!.name, '宠物');
      expect(draft.newAccount!.currency, 'CNY');
    });

    test('newAccount 路径或币种非法时拒绝', () {
      for (final content in [
        '{"postings":[{"account":"Expenses:Pets","amount":"1"},'
            '{"account":"Assets:Bank","amount":null}],'
            '"newAccount":{"account":"Expenses:pets","name":"宠物"}}',
        '{"postings":[{"account":"Expenses:Pets","amount":"1"},'
            '{"account":"Assets:Bank","amount":null}],'
            '"newAccount":{"account":"Expenses:Pets","currency":"cny"}}',
        '{"postings":[{"account":"Expenses:Pets","amount":"1"},'
            '{"account":"Assets:Bank","amount":null}],'
            '"newAccount":"Expenses:Pets"}',
      ]) {
        expect(
          () => LlmClient.parseDraft(
            content,
            accounts: accounts,
            currency: 'CNY',
            today: '2026-12-04',
          ),
          throwsFormatException,
          reason: content,
        );
      }
    });

    test('newAccount 已存在或未被 posting 引用时忽略建议', () {
      final existing = LlmClient.parseDraftDetailed(
        '{"postings":[{"account":"Expenses:Food","amount":"35"},'
        '{"account":"Assets:Bank","amount":null}],'
        '"newAccount":{"account":"Expenses:Food","name":"餐饮"}}',
        accounts: accounts,
        currency: 'CNY',
        today: '2026-12-04',
      );
      expect(existing.newAccount, isNull);

      final unused = LlmClient.parseDraftDetailed(
        '{"postings":[{"account":"Expenses:Food","amount":"35"},'
        '{"account":"Assets:Bank","amount":null}],'
        '"newAccount":{"account":"Expenses:Pets","name":"宠物"}}',
        accounts: accounts,
        currency: 'CNY',
        today: '2026-12-04',
      );
      expect(unused.newAccount, isNull);
      expect(unused.transaction.postings.first.account, 'Expenses:Food');
    });

    test('posting 使用未知账户但不符合 newAccount 建议时仍拒绝', () {
      expect(
        () => LlmClient.parseDraft(
          '{"postings":[{"account":"Expenses:Pets","amount":"1"},'
          '{"account":"Assets:Bank","amount":null}],'
          '"newAccount":{"account":"Expenses:Other","name":null}}',
          accounts: accounts,
          currency: 'CNY',
          today: '2026-12-04',
        ),
        throwsFormatException,
      );
    });
  });

  group('LlmClient.parseAccountNameDraft', () {
    test('解析 JSON 并容忍 markdown 包裹与 null 别名', () {
      final suggestion = LlmClient.parseAccountNameDraft(
        '```json\n{"account":"Liabilities:CreditCard:CMB","name":"招商银行信用卡"}\n```',
      );
      expect(suggestion.account, 'Liabilities:CreditCard:CMB');
      expect(suggestion.name, '招商银行信用卡');

      final noAlias = LlmClient.parseAccountNameDraft(
        '{"account":"Assets:WeChat","name":null}',
      );
      expect(noAlias.account, 'Assets:WeChat');
      expect(noAlias.name, isNull);
    });

    test('拒绝非法根账户、非法路径和非字符串别名', () {
      for (final content in [
        '{"account":"Assets:We Chat","name":null}',
        '{"account":"Foo:Bar","name":null}',
        '{"account":"Assets","name":null}',
        '{"account":"Assets:bank","name":null}',
      ]) {
        expect(
          () => LlmClient.parseAccountNameDraft(content),
          throwsFormatException,
          reason: content,
        );
      }
      expect(
        () => LlmClient.parseAccountNameDraft(
          '{"account":"Assets:WeChat","name":123}',
        ),
        throwsFormatException,
      );
    });
  });

  group('LlmClient.suggestAccountName（mock 服务）', () {
    late HttpServer server;
    late String baseUrl;
    Map<String, dynamic>? lastRequest;

    setUp(() async {
      lastRequest = null;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUrl = 'http://127.0.0.1:${server.port}/v1';
      server.listen((request) async {
        lastRequest =
            jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>;
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'choices': [
            {
              'message': {
                'content':
                    '{"account":"Expenses:Food:Coffee","name":"咖啡"}',
              },
            },
          ],
        }));
        await request.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    test('发送账户用途并校验分级路径', () async {
      final client = LlmClient(
          LlmConfig(baseUrl: baseUrl, apiKey: 'secret', model: 'test-model'));
      final suggestion = await client.suggestAccountName(
        '公司楼下的咖啡支出',
        accounts: accounts,
      );
      expect(suggestion.account, 'Expenses:Food:Coffee');
      expect(suggestion.name, '咖啡');
      expect(lastRequest!['model'], 'test-model');
      final messages = lastRequest!['messages'] as List<dynamic>;
      expect(messages.last['content'], '公司楼下的咖啡支出');
      final system = messages[0]['content'] as String;
      expect(system, contains('Expenses:Food'));
      expect(system, contains('不得创造其他一级类型'));
      // 固定说明与输出格式在前，动态账户列表在最后，便于复用缓存前缀。
      final format = system.indexOf('只输出 JSON');
      final accountsStart = system.indexOf('以下是账本已有账户');
      final firstAccount = system.indexOf('Expenses:Food');
      expect(format, greaterThanOrEqualTo(0));
      expect(format, lessThan(accountsStart));
      expect(accountsStart, lessThan(firstAccount));
    });
  });

  group('LlmClient.parseEntry（mock 服务）', () {
    late HttpServer server;
    late String baseUrl;
    Map<String, dynamic>? lastRequest;
    Map<String, String>? lastHeaders;
    var responseBody = '';
    var statusCode = 200;

    setUp(() async {
      lastRequest = null;
      lastHeaders = null;
      responseBody = '';
      statusCode = 200;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUrl = 'http://127.0.0.1:${server.port}/v1';
      server.listen((request) async {
        lastHeaders = _headersOf(request.headers);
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
      expect(system, contains('newAccount'));
      expect(lastRequest!['messages'][1]['content'],
          '午饭 __MB_AMOUNT_1__ 元');
      expect(lastRequest!['messages'][1]['content'] as String,
          isNot(contains('35')));
    });

    test('仅对 opencode.ai 域名发送 OpenCode 专属头', () async {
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
      await client.parseEntry('午饭 35 元',
          accounts: accounts, now: DateTime(2026, 12, 4));
      // 本地 mock 不是 opencode.ai，不应发送 OpenCode 专属头；UA 仍标识客户端。
      expect(lastHeaders!['x-opencode-session'], isNull);
      expect(lastHeaders!['x-opencode-client'], isNull);
      expect(lastHeaders!['user-agent'], startsWith('MasterBean/'));

      // OpenCode 主域名及子域名才附加专属头。
      expect(
          LlmClient.isOpenCodeBaseUrl('https://opencode.ai/zen/go/v1'), isTrue);
      expect(LlmClient.isOpenCodeBaseUrl('https://api.opencode.ai/v1'), isTrue);
      expect(
          LlmClient.isOpenCodeBaseUrl('https://OPENCODE.AI/inference/go'),
          isTrue);
      for (final nonOpenCode in [
        'https://api.openai.com/v1',
        'https://opencode.ai.evil.example/v1',
        'http://localhost:11434/v1',
        'http://127.0.0.1:8080/v1',
        'not-a-url',
      ]) {
        expect(LlmClient.isOpenCodeBaseUrl(nonOpenCode), isFalse,
            reason: nonOpenCode);
        expect(LlmClient.openCodeHeaders(nonOpenCode, 's'), isEmpty,
            reason: nonOpenCode);
      }

      final custom = LlmClient(
        LlmConfig(
          baseUrl: 'https://opencode.ai/zen/go/v1',
          apiKey: 'secret',
          model: 'test-model',
        ),
        sessionId: 'conversation-42',
      );
      final headers = LlmClient.openCodeHeaders(
          custom.config.baseUrl, custom.sessionId);
      expect(headers['x-opencode-client'], 'master-bean');
      expect(headers['x-opencode-session'], 'conversation-42');
    });

    test('默认会话 ID 持久化，跨实例/配置保存/重启保持稳定', () {
      final tmp = Directory.systemTemp.createTempSync('llm_session_test');
      final previous = AppConfig.configPathOverride;
      AppConfig.configPathOverride = '${tmp.path}/config.json';
      try {
        final config = LlmConfig(
          baseUrl: 'https://opencode.ai/zen/go/v1',
          apiKey: 'secret',
          model: 'test-model',
        );
        final first = LlmClient(config);
        final second = LlmClient(config);
        final uuid = RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
        expect(first.sessionId, second.sessionId);
        expect(first.sessionId, matches(uuid));

        // 设置页保存 LLM 配置时不能覆盖、轮换 llmSession 会话。
        LlmConfig(
          baseUrl: config.baseUrl,
          apiKey: 'changed',
          model: 'other-model',
        ).save();
        final reopened = LlmClient(LlmConfig.load()!);
        expect(reopened.sessionId, first.sessionId);

        // 另一个安装目录拥有独立会话 ID。
        final other = LlmSessionId.loadOrCreate(
          path: '${tmp.path}/other/config.json',
        );
        expect(other, matches(uuid));
        expect(other, isNot(first.sessionId));
      } finally {
        AppConfig.configPathOverride = previous;
        tmp.deleteSync(recursive: true);
      }
    });

    test('不同 LLM 功能使用各自持久且互不相同的会话 ID', () {
      final tmp = Directory.systemTemp.createTempSync('llm_feature_session');
      final previous = AppConfig.configPathOverride;
      final path = '${tmp.path}/config.json';
      AppConfig.configPathOverride = path;
      try {
        final entry = LlmSessionId.forFeature(LlmSessionId.entryFeature);
        final account =
            LlmSessionId.forFeature(LlmSessionId.accountNameFeature);
        final uuid = RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
        expect(entry, matches(uuid));
        expect(account, matches(uuid));
        expect(entry, isNot(account));

        // 重复读取与保存 LLM 配置后各功能 ID 保持不变。
        expect(LlmSessionId.forFeature(LlmSessionId.entryFeature), entry);
        expect(
          LlmSessionId.forFeature(LlmSessionId.accountNameFeature),
          account,
        );
        LlmConfig(
          baseUrl: 'https://opencode.ai/zen/go/v1',
          apiKey: 'secret',
          model: 'test-model',
        ).save();
        expect(LlmSessionId.forFeature(LlmSessionId.entryFeature), entry);
        expect(
          LlmSessionId.forFeature(LlmSessionId.accountNameFeature),
          account,
        );
      } finally {
        AppConfig.configPathOverride = previous;
        tmp.deleteSync(recursive: true);
      }
    });

    test('system prompt 稳定前缀在前，日期等易变上下文在后', () async {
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
      await client.parseEntry('午饭 35 元',
          accounts: accounts, now: DateTime(2026, 12, 4));
      final system = lastRequest!['messages'][0]['content'] as String;
      final rules = system.indexOf('规则：');
      final accountList = system.indexOf('Expenses:Food');
      final date = system.indexOf('当前日期：2026-12-04');
      final maskRule = system.indexOf('__MB_AMOUNT_N__');
      expect(rules, greaterThanOrEqualTo(0));
      expect(rules, lessThan(accountList));
      expect(accountList, lessThan(date));
      expect(date, lessThan(maskRule));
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

    test('脱敏检查失败时默认不发送网络请求', () async {
      final client = LlmClient(
          LlmConfig(baseUrl: baseUrl, apiKey: '', model: 'm'));
      await expectLater(
        client.parseEntry('午饭 2 万元', accounts: accounts),
        throwsA(isA<LlmAmountMaskingException>()),
      );
      expect(lastRequest, isNull);
    });

    test('用户明确同意后本次发送完整原文', () async {
      responseBody = jsonEncode({
        'choices': [
          {
            'message': {
              'content': '{"date":"2026-12-04","narration":"工资","postings":['
                  '{"account":"Assets:Bank","amount":"20000"},'
                  '{"account":"Income:Salary","amount":null}]}'
            }
          }
        ]
      });
      final client = LlmClient(
          LlmConfig(baseUrl: baseUrl, apiKey: '', model: 'm'));
      final txn = await client.parseEntry(
        '工资 2 万元',
        accounts: accounts,
        allowUnmaskedOnMaskFailure: true,
      );
      expect(lastRequest!['messages'][1]['content'], '工资 2 万元');
      expect(txn.postings.first.amount!.number.toPlainString(), '20000');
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

    test('parseEntryDraft 返回新账户建议并记录日志', () async {
      responseBody = jsonEncode({
        'choices': [
          {
            'message': {
              'content': '{"date":"2026-12-04","narration":"买猫粮","postings":['
                  '{"account":"Expenses:Pets","amount":"__MB_AMOUNT_1__"},'
                  '{"account":"Assets:Bank","amount":null}],'
                  '"newAccount":{"account":"Expenses:Pets","name":"宠物","currency":"CNY"}}'
            }
          }
        ]
      });
      final tmp = Directory.systemTemp.createTempSync('llm_log_new_account');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final logger = AppLogger(enabled: true, directory: tmp.path);
      final client = LlmClient(
        LlmConfig(baseUrl: baseUrl, apiKey: '', model: 'test-model'),
        logger: logger,
      );
      final draft = await client.parseEntryDraft(
        '买猫粮 100 元',
        accounts: accounts,
        now: DateTime(2026, 12, 4),
      );
      expect(draft.transaction.postings.first.account, 'Expenses:Pets');
      expect(draft.transaction.postings.first.amount!.number.toPlainString(),
          '100');
      expect(draft.newAccount!.account, 'Expenses:Pets');
      expect(draft.newAccount!.name, '宠物');
      final text = tmp.listSync().whereType<File>().single.readAsStringSync();
      expect(text, contains('"newAccount"'));
      expect(text, contains('"account":"Expenses:Pets"'));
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

    test('单个字段类型错误只回退该字段', () {
      final loaded = LlmConfig.fromJson(const {
        'baseUrl': 'https://api.example.com',
        'apiKey': 123,
        'model': 'gpt-4o',
        'defaultPaymentAccount': 123,
        'maskAmounts': 'no',
      });
      expect(loaded.baseUrl, 'https://api.example.com');
      expect(loaded.apiKey, '');
      expect(loaded.model, 'gpt-4o');
      expect(loaded.defaultPaymentAccount, isNull);
      expect(loaded.maskAmounts, isTrue);
    });

    test('配置文件中单个字段损坏时其余字段仍能加载', () {
      final tmp = Directory.systemTemp.createTempSync('llm_cfg_bad_field');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final path = '${tmp.path}/config.json';
      File(path).writeAsStringSync(
        '{"llm":{"baseUrl":"https://api.example.com/v1",'
        '"apiKey":"sk-test","model":"gpt-4o",'
        '"defaultPaymentAccount":123,"maskAmounts":"yes"}}',
      );
      final loaded = LlmConfig.load(path: path);
      expect(loaded, isNotNull);
      expect(loaded!.baseUrl, 'https://api.example.com/v1');
      expect(loaded.apiKey, 'sk-test');
      expect(loaded.model, 'gpt-4o');
      expect(loaded.defaultPaymentAccount, isNull);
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
