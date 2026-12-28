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

    test('英文金额符号、代码与货币单词脱敏并可在本地还原', () {
      final cases = <String, (String, String)>{
        'lunch 35': ('lunch __MB_AMOUNT_1__', '35'),
        'taxi yesterday 12.5': (
          'taxi yesterday __MB_AMOUNT_1__',
          '12.5',
        ),
        'salary 2000 USD': ('salary __MB_AMOUNT_1__ USD', '2000'),
        r'hotel $120.50': (r'hotel $__MB_AMOUNT_1__', '120.50'),
        'train €30': ('train €__MB_AMOUNT_1__', '30'),
        'book £9.99': ('book £__MB_AMOUNT_1__', '9.99'),
        'fee 1000 JPY': ('fee __MB_AMOUNT_1__ JPY', '1000'),
        'bonus 500 dollars': ('bonus __MB_AMOUNT_1__ dollars', '500'),
        'rent 800 euros': ('rent __MB_AMOUNT_1__ euros', '800'),
        'tip 2 pounds': ('tip __MB_AMOUNT_1__ pounds', '2'),
        'gift 300 yuan': ('gift __MB_AMOUNT_1__ yuan', '300'),
        'invoice 400 CAD': ('invoice __MB_AMOUNT_1__ CAD', '400'),
        'refund 50 AUD': ('refund __MB_AMOUNT_1__ AUD', '50'),
        'deposit 60 SGD': ('deposit __MB_AMOUNT_1__ SGD', '60'),
        'phone 70 KRW': ('phone __MB_AMOUNT_1__ KRW', '70'),
        'meal 80 HKD': ('meal __MB_AMOUNT_1__ HKD', '80'),
        'salary 90 CNY': ('salary __MB_AMOUNT_1__ CNY', '90'),
        'payment 100 RMB': ('payment __MB_AMOUNT_1__ RMB', '100'),
        'USD 2000': ('USD __MB_AMOUNT_1__', '2000'),
        '2000USD': ('__MB_AMOUNT_1__USD', '2000'),
        '300euro': ('__MB_AMOUNT_1__euro', '300'),
      };
      for (final entry in cases.entries) {
        final masked = LlmAmountMasker.mask(entry.key);
        expect(
          masked.hasIssues,
          isFalse,
          reason: '${entry.key}: ${masked.issues.map((i) => i.snippet)}',
        );
        expect(masked.text, entry.value.$1, reason: entry.key);
        expect(
          masked.restore('{"amount":"__MB_AMOUNT_1__"}'),
          '{"amount":"${entry.value.$2}"}',
          reason: entry.key,
        );
      }
    });

    test('英文日期、序数与时间表达式不脱敏也不报错', () {
      for (final input in [
        'meeting 2026-12-25',
        'meeting 12/25/2026',
        'meeting 25-12-2026',
        'meeting Dec 25',
        'meeting 25 Dec',
        'meeting December 25, 2026',
        'meeting Dec 25th, 2026',
        'meeting Dec 25, 2026',
        'meeting Dec-25-2026',
        'meeting 25-Dec-2026',
        'meeting December 2026',
        'meeting on the 25th',
        'meeting on the 1st, 2nd, 3rd',
        'call yesterday',
        'call today',
        'call tomorrow',
        'call next Monday',
        'meeting at 12:30 pm',
        'meeting at 5pm',
        'meeting at 5 pm',
        'meeting at 9 a.m.',
        'meeting May 2026',
      ]) {
        final masked = LlmAmountMasker.mask(input);
        expect(masked.hasMaskedAmounts, isFalse, reason: input);
        expect(
          masked.hasIssues,
          isFalse,
          reason: '$input: ${masked.issues.map((i) => i.snippet)}',
        );
        expect(masked.text, input, reason: input);
      }
    });

    test('英文数量、时间与度量单位不脱敏也不报错', () {
      for (final input in [
        'buy 2 cups of coffee',
        'order 3 items',
        'reserve for 5 people',
        'wait 2 hours',
        'cook 30 minutes',
        'stay 3 days',
        'leave in 2 weeks',
        'save for 3 months',
        'plan 2 years',
        'need 1.5kg flour',
        'drive 5km',
        'pour 250 ml',
        'cut 10 cm',
        'run 2 m',
        'hold 5 kg',
        'wait 10 mins',
        'wait 2 wks',
        'weigh 2 lbs',
        'stay 3 nights',
      ]) {
        final masked = LlmAmountMasker.mask(input);
        expect(masked.hasMaskedAmounts, isFalse, reason: input);
        expect(
          masked.hasIssues,
          isFalse,
          reason: '$input: ${masked.issues.map((i) => i.snippet)}',
        );
        expect(masked.text, input, reason: input);
      }
      final mixed = LlmAmountMasker.mask('2 cups coffee 35');
      expect(mixed.hasIssues, isFalse);
      expect(mixed.hasMaskedAmounts, isTrue);
      expect(mixed.text, '2 cups coffee __MB_AMOUNT_1__');
      expect(mixed.restore('"__MB_AMOUNT_1__"'), '"35"');
    });

    test('英文不支持的金额写法仍暂停且不部分脱敏', () {
      final cases = {
        'salary 2k': ('2k', CoreErrorCode.maskUnsupportedLetterAfterNumber),
        'bonus 1e3 USD': ('1e3', CoreErrorCode.maskUnsupportedScientificNotation),
        'amount 1,00,000 USD': (
          '1,00,000',
          CoreErrorCode.maskInvalidNumberFormat,
        ),
        'lunch 35,00 USD': ('35,00', CoreErrorCode.maskInvalidNumberFormat),
      };
      for (final entry in cases.entries) {
        final masked = LlmAmountMasker.mask(entry.key);
        expect(masked.hasIssues, isTrue, reason: entry.key);
        expect(masked.hasMaskedAmounts, isFalse, reason: entry.key);
        expect(masked.text, entry.key, reason: entry.key);
        final issue = masked.issues.firstWhere(
          (issue) => issue.snippet.contains(entry.value.$1),
          orElse: () => throw TestFailure('缺少片段 ${entry.value.$1}: ${entry.key}'),
        );
        expect(issue.error?.code, entry.value.$2, reason: entry.key);
        final english = issue.localizedMessage(DataLanguage.en);
        expect(english, isNotEmpty, reason: entry.key);
        expect(english, isNot(contains('暂')), reason: entry.key);
      }
    });

    test('英文货币语境下没有阿拉伯数字时仍需确认', () {
      for (final input in [
        'salary in USD',
        'pay in dollars',
        'price in euros',
        'fee in GBP',
      ]) {
        final masked = LlmAmountMasker.mask(input);
        expect(masked.hasIssues, isTrue, reason: input);
        expect(
          masked.issues.single.kind,
          LlmMaskIssueKind.unrecognizedAmount,
          reason: input,
        );
      }
      expect(LlmAmountMasker.mask('USDA organic vegetables').hasIssues, isFalse);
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

    test('畸形 JSON 结构返回结构化 FormatException 而不是 TypeError', () {
      final cases = <String, CoreErrorCode>{
        '{"postings":"not-a-list"}': CoreErrorCode.llmDraftNeedsTwoPostings,
        '{"postings":[123,456]}':
            CoreErrorCode.llmDraftPostingMustBeJsonObject,
        '{"date":20261204,"postings":['
                '{"account":"Expenses:Food","amount":"1"},'
                '{"account":"Assets:Bank","amount":null}]}':
            CoreErrorCode.llmInvalidDate,
        '{"postings":[{"account":123,"amount":"1"},'
                '{"account":"Assets:Bank","amount":null}]}':
            CoreErrorCode.llmAccountNotOpen,
      };
      for (final entry in cases.entries) {
        try {
          LlmClient.parseDraft(
            entry.key,
            accounts: accounts,
            currency: 'CNY',
            today: '2026-12-04',
          );
          fail('应拒绝畸形草稿: ${entry.key}');
        } on FormatException catch (error) {
          expect(error, isA<CoreStructuredError>());
          expect(
            (error as CoreStructuredError).coreError.code,
            entry.value,
            reason: entry.key,
          );
        }
      }
    });

    test('可选字段类型异常时容忍为缺失而不崩溃', () {
      final draft = LlmClient.parseDraftDetailed(
        '{"date":"","payee":123,"narration":false,"postings":['
        '{"account":"Expenses:Food","amount":"35","currency":123},'
        '{"account":"Assets:Bank","amount":null,"currency":null}]}',
        accounts: accounts,
        currency: 'CNY',
        today: '2026-12-04',
      );
      expect(draft.transaction.date, '2026-12-04');
      expect(draft.transaction.payee, isNull);
      expect(draft.transaction.narration, '');
      expect(draft.transaction.postings.first.amount!.currency, 'CNY');
      expect(draft.transaction.postings.last.amount, isNull);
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
      try {
        await client.suggestAccountName('   ');
        fail('应拒绝空用途');
      } on ArgumentError catch (error) {
        expect(
          (error as CoreStructuredError).coreError.code,
          CoreErrorCode.accountPurposeCannotBeEmpty,
        );
      }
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

    test('英文界面生成英文账户命名 prompt 且保持缓存前缀顺序', () async {
      final client = LlmClient(
          LlmConfig(baseUrl: baseUrl, apiKey: 'secret', model: 'test-model'));
      final suggestion = await client.suggestAccountName(
        'coffee near the office',
        accounts: accounts,
        languageCode: 'en-US',
      );
      expect(suggestion.account, 'Expenses:Food:Coffee');
      final messages = lastRequest!['messages'] as List<dynamic>;
      expect(messages.last['content'], 'coffee near the office');
      final system = messages[0]['content'] as String;
      expect(system, contains('account naming assistant'));
      expect(system, contains('English alias'));
      expect(system, isNot(contains('简洁中文别名')));
      expect(system, isNot(contains('只输出 JSON')));
      final format = system.indexOf('Output only a JSON object');
      final accountsStart = system.indexOf('Existing accounts in the ledger');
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

        // 配置目录不可写时退回进程内稳定 ID，不抛异常也不漂移。
        final blockedDir = Directory('${tmp.path}/as_file')
          ..createSync(recursive: true);
        final fallback1 = LlmSessionId.loadOrCreate(path: blockedDir.path);
        final fallback2 = LlmSessionId.loadOrCreate(path: blockedDir.path);
        expect(fallback1, matches(uuid));
        expect(fallback1, fallback2);
        expect(
          LlmSessionId.forFeature('  ', path: blockedDir.path),
          fallback1,
        );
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

    test('英文输入端到端：脱敏请求、英文 prompt 与本地还原', () async {
      responseBody = jsonEncode({
        'choices': [
          {
            'message': {
              'content':
                  '{"date":"2026-12-24","narration":"Expense","postings":['
                  '{"account":"Expenses:Food","amount":"__MB_AMOUNT_1__",'
                  '"currency":"CNY"},'
                  '{"account":"Assets:Bank","amount":null}]}'
            }
          }
        ]
      });
      final client = LlmClient(
          LlmConfig(baseUrl: baseUrl, apiKey: 'secret', model: 'test-model'));
      final cases = {
        'lunch 35': ('lunch __MB_AMOUNT_1__', '35'),
        'taxi yesterday 12.5': ('taxi yesterday __MB_AMOUNT_1__', '12.5'),
        'salary 2000 USD': ('salary __MB_AMOUNT_1__ USD', '2000'),
      };
      for (final entry in cases.entries) {
        lastRequest = null;
        final txn = await client.parseEntry(
          entry.key,
          accounts: accounts,
          now: DateTime(2026, 12, 25),
          languageCode: 'en',
        );
        expect(txn.postings.first.amount!.number.toPlainString(), entry.value.$2,
            reason: entry.key);
        final messages = lastRequest!['messages'] as List<dynamic>;
        expect(messages.last['content'], entry.value.$1, reason: entry.key);
        final system = messages[0]['content'] as String;
        expect(system, contains('double-entry bookkeeping (beancount) assistant'));
        expect(system, contains('lunch 35'));
        expect(system, contains('taxi yesterday 12.5'));
        expect(system, contains('salary 2000 USD'));
        expect(system, contains('Resolve relative dates'));
        expect(system, contains('Current date: 2026-12-25'));
        expect(system, contains('Default currency: CNY'));
        expect(system, contains('(alias: 餐饮)'));
        expect(system, contains('__MB_AMOUNT_N__'));
        expect(system, isNot(contains('规则：')));
      }
    });

    test('英文 system prompt 结构缓存友好且跨日固定前缀不变', () async {
      responseBody = jsonEncode({
        'choices': [
          {
            'message': {
              'content': '{"date":"2026-12-24","narration":"Lunch","postings":['
                  '{"account":"Expenses:Food","amount":"__MB_AMOUNT_1__"},'
                  '{"account":"Assets:Bank","amount":null}]}'
            }
          }
        ]
      });
      final client = LlmClient(LlmConfig(
        baseUrl: baseUrl,
        apiKey: '',
        model: 'test-model',
        defaultPaymentAccount: 'Assets:Cash',
      ));

      Future<String> requestSystem(DateTime now) async {
        await client.parseEntry(
          'lunch 35',
          accounts: accounts,
          now: now,
          languageCode: 'en',
        );
        return lastRequest!['messages'][0]['content'] as String;
      }

      final day1 = await requestSystem(DateTime(2026, 12, 24));
      final day2 = await requestSystem(DateTime(2026, 12, 25));
      final rules = day1.indexOf('Rules:');
      final accountList = day1.indexOf('Expenses:Food');
      final context = day1.indexOf('Context:');
      final date = day1.indexOf('Current date: 2026-12-24');
      final maskRule = day1.indexOf('__MB_AMOUNT_N__');
      expect(rules, greaterThanOrEqualTo(0));
      expect(rules, lessThan(accountList));
      expect(accountList, lessThan(context));
      expect(context, lessThan(date));
      expect(date, lessThan(maskRule));
      expect(
        day1,
        contains('default payment account: Assets:Cash'),
      );
      expect(day1, contains('explicit payment account mentioned'));
      expect(day2, contains('Current date: 2026-12-25'));
      final day1Prefix = day1.substring(0, day1.indexOf('Current date:'));
      final day2Prefix = day2.substring(0, day2.indexOf('Current date:'));
      expect(day2Prefix, day1Prefix);
    });

    test('英文不支持的金额写法默认暂停发送且不请求服务', () async {
      final client = LlmClient(
          LlmConfig(baseUrl: baseUrl, apiKey: '', model: 'm'));
      try {
        await client.parseEntry(
          'salary 2k',
          accounts: accounts,
          languageCode: 'en',
        );
        fail('应暂停发送');
      } on LlmAmountMaskingException catch (e) {
        expect(e.messageIn(DataLanguage.en), startsWith('Amount masking incomplete: '));
        expect(e.messageIn(DataLanguage.en), contains('Letter "k"'));
      }
      expect(lastRequest, isNull);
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
      try {
        await client.parseEntry('x', accounts: accounts);
        fail('应抛出 StateError');
      } on StateError catch (error) {
        expect(error, isA<CoreStructuredError>());
        final structured = error as CoreStructuredError;
        expect(structured.coreError.code, CoreErrorCode.llmRequestFailed);
        expect(structured.coreError.params['statusCode'], 500);
        expect(
          formatCoreError(error, language: DataLanguage.en),
          contains('LLM request failed (500)'),
        );
      }
    });

    test('连接被拒绝转换为结构化连接错误', () async {
      // 先占用再释放端口，得到本机几乎必然拒绝连接的地址。
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = probe.port;
      await probe.close();
      final client = LlmClient(
        LlmConfig(
          baseUrl: 'http://127.0.0.1:$port/v1',
          apiKey: '',
          model: 'm',
        ),
        logger: AppLogger(enabled: false),
      );
      try {
        await client.parseEntry('午饭 35 元', accounts: accounts);
        fail('应抛出连接失败');
      } on StateError catch (error) {
        expect(error, isA<CoreStructuredError>());
        expect(
          (error as CoreStructuredError).coreError.code,
          CoreErrorCode.llmConnectionFailed,
        );
      }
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
