import 'dart:convert';
import 'dart:io';

import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

QuoteGatewayConfig config() => const QuoteGatewayConfig(
  enabled: true,
  endpoint: 'https://quote.test/',
  apiKey: 'k1',
);

Map<String, dynamic> payload({
  String symbol = 'SH-600519',
  String price = '1700.00',
  String date = '2026-12-11',
}) => {
  'asOf': date,
  'quotes': [
    {
      'symbol': symbol,
      'name': '贵州茅台',
      'price': price,
      'currency': 'CNY',
      'date': date,
      'source': 'tencent',
      'stale': false,
      'fetchedAt': '2026-12-13T10:00:00+08:00',
    },
  ],
  'errors': [],
  'meta': {'latencyMs': 12},
};

void main() {
  group('QuoteGatewayConfig', () {
    test('默认关闭，未配置 endpoint 时不构造请求', () {
      expect(const QuoteGatewayConfig().isConfigured, isFalse);
      expect(
        const QuoteGatewayConfig(enabled: true, endpoint: ' ').isConfigured,
        isFalse,
      );
    });

    test('quotesUri 去掉末尾斜杠并编码 symbols', () {
      final uri = config().quotesUri(['SH-600519', 'FUND-000001']);
      expect(uri.path, '/v1/quotes');
      expect(uri.queryParameters['symbols'], 'SH-600519,FUND-000001');
      expect(uri.host, 'quote.test');
    });

    test('单个字段类型错误只回退该字段', () {
      final loaded = QuoteGatewayConfig.fromJson(const {
        'enabled': 'yes',
        'endpoint': 123,
        'apiKey': false,
        'timeoutMs': 'slow',
      });
      expect(loaded.enabled, isFalse);
      expect(loaded.endpoint, '');
      expect(loaded.apiKey, '');
      expect(loaded.timeoutMs, 8000);
    });

    test('配置文件单个字段损坏时其余字段与 timeoutMs 仍能加载', () {
      final tmp = Directory.systemTemp.createTempSync('quote_cfg_bad_field');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final path = '${tmp.path}/config.json';
      File(path).writeAsStringSync(
        '{"quoteGateway":{"enabled":true,'
        '"endpoint":"https://quote.example.com","apiKey":123,'
        '"timeoutMs":1500}}',
      );
      final loaded = QuoteGatewayConfig.load(path: path);
      expect(loaded.enabled, isTrue);
      expect(loaded.endpoint, 'https://quote.example.com');
      expect(loaded.apiKey, '');
      expect(loaded.timeoutMs, 1500);
    });
  });

  group('QuoteGatewayClient', () {
    test('解析 quotes/errors/asOf，并带上 API Key 请求头', () async {
      Uri? requested;
      Map<String, String>? headers;
      final client = QuoteGatewayClient(
        config: config(),
        httpGet: (uri, h) async {
          requested = uri;
          headers = h;
          return jsonEncode({
            ...payload(),
            'errors': [
              {'symbol': 'FUND-000001', 'reason': 'not_found'},
            ],
          });
        },
      );
      final result = await client.fetch(['SH-600519', 'FUND-000001']);
      expect(requested!.queryParameters['symbols'], 'SH-600519,FUND-000001');
      expect(headers!['X-Quote-Key'], 'k1');
      expect(headers!['accept'], 'application/json');
      expect(result.asOf, '2026-12-11');
      expect(result.quotes.keys.single, 'SH-600519');
      final quote = result.quotes['SH-600519']!;
      expect(quote.price.compareTo(Decimal.parse('1700')), 0);
      expect(quote.date, '2026-12-11');
      expect(quote.source, 'tencent');
      expect(quote.fetchedAt, '2026-12-13T10:00:00+08:00');
      expect(result.errors, {'FUND-000001': 'not_found'});
      expect(result.latencyMs, 12);
    });

    test('单个坏数据只影响该证券，不拖垮整批', () async {
      final client = QuoteGatewayClient(
        config: config(),
        httpGet: (uri, headers) async => jsonEncode(payload(price: '0')),
      );
      final result = await client.fetch(['SH-600519']);
      expect(result.quotes, isEmpty);
      expect(result.errors, {'SH-600519': 'parse_error'});
    });

    test('非法日历日期按坏数据处理', () async {
      final client = QuoteGatewayClient(
        config: config(),
        httpGet: (uri, headers) async =>
            jsonEncode(payload(date: '2026-02-30')),
      );
      final result = await client.fetch(['SH-600519']);
      expect(result.quotes, isEmpty);
      expect(result.errors, {'SH-600519': 'parse_error'});
    });

    test('超过 50 个代码自动分批并合并，asOf 取最大值', () async {
      final symbols = List.generate(
        60,
        (i) => 'FUND-${(100000 + i).toString()}',
      );
      final uris = <Uri>[];
      final client = QuoteGatewayClient(
        config: config(),
        httpGet: (uri, headers) async {
          uris.add(uri);
          final batch = uri.queryParameters['symbols']!.split(',');
          return jsonEncode({
            'asOf': uris.length == 1 ? '2026-12-10' : '2026-12-11',
            'quotes': [
              for (final symbol in batch)
                {
                  'symbol': symbol,
                  'name': symbol,
                  'price': '1.0000',
                  'currency': 'CNY',
                  'date': '2026-12-11',
                  'source': 'tencent',
                },
            ],
            'errors': [],
          });
        },
      );
      final result = await client.fetch(symbols);
      expect(uris, hasLength(2));
      expect(result.quotes, hasLength(60));
      expect(result.asOf, '2026-12-11');
    });

    test('多批中单批失败仍保留其他批次的成功结果', () async {
      final symbols = List.generate(
        60,
        (i) => 'FUND-${(100000 + i).toString()}',
      );
      final uris = <Uri>[];
      final client = QuoteGatewayClient(
        config: config(),
        httpGet: (uri, headers) async {
          uris.add(uri);
          final batch = uri.queryParameters['symbols']!.split(',');
          // 第二批模拟 HTTP 502，抛异常；第一批正常返回。
          if (uris.length == 2) {
            throw const QuoteGatewayException('行情网关请求失败', statusCode: 502);
          }
          return jsonEncode({
            'asOf': '2026-12-11',
            'quotes': [
              for (final symbol in batch)
                {
                  'symbol': symbol,
                  'name': symbol,
                  'price': '1.0000',
                  'currency': 'CNY',
                  'date': '2026-12-11',
                  'source': 'tencent',
                },
            ],
            'errors': [],
          });
        },
      );
      final result = await client.fetch(symbols);
      // 第一批 50 个成功，被保留。
      expect(result.quotes, hasLength(50));
      // 第二批 10 个全部进入 errors。
      expect(result.errors, hasLength(10));
      for (final symbol in symbols.skip(50)) {
        expect(result.errors[symbol], 'request_failed_502');
      }
      expect(result.quotes.keys, isNot(contains(symbols.last)));
      expect(result.asOf, '2026-12-11');
    });

    test('港股短代码分批失败时 errors 使用原始 commodity', () async {
      final symbols = [
        for (var i = 0; i < 50; i++) 'FUND-${100000 + i}',
        'HK-1810',
      ];
      var requests = 0;
      final client = QuoteGatewayClient(
        config: config(),
        httpGet: (uri, headers) async {
          requests++;
          if (requests == 2) {
            throw const QuoteGatewayException('行情网关请求失败', statusCode: 502);
          }
          final batch = uri.queryParameters['symbols']!.split(',');
          return jsonEncode({
            'quotes': [
              for (final symbol in batch)
                {
                  'symbol': symbol,
                  'price': '1.0000',
                  'currency': 'CNY',
                  'date': '2026-12-11',
                },
            ],
          });
        },
      );
      final result = await client.fetch(symbols);
      expect(result.quotes, hasLength(50));
      expect(result.errors, {'HK-1810': 'request_failed_502'});
    });

    test('港股短代码补零上传并映射回原 commodity', () async {
      Uri? requested;
      final client = QuoteGatewayClient(
        config: config(),
        httpGet: (uri, headers) async {
          requested = uri;
          final batch = uri.queryParameters['symbols']!.split(',');
          return jsonEncode({
            'asOf': '2026-12-11',
            'quotes': [
              for (final symbol in batch)
                {
                  'symbol': symbol,
                  'name': '小米集团-W',
                  'price': '40.00',
                  'currency': 'CNY',
                  'date': '2026-12-11',
                  'source': 'tencent',
                },
            ],
            'errors': [],
          });
        },
      );
      final result = await client.fetch([
        'HK-1810',
        'SH-510300',
        'FUND-005827',
      ]);
      expect(
        requested!.queryParameters['symbols'],
        'HK-01810,SH-510300,FUND-005827',
      );
      expect(
        result.quotes.keys,
        containsAll(['HK-1810', 'SH-510300', 'FUND-005827']),
      );
    });

    test('非 2xx 响应向上抛出网关异常并保留服务端错误详情', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.statusCode = 400;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'error': {
              'reason': 'bad_request',
              'message': 'Invalid HK symbol: HK-1810',
            },
          }),
        );
        await request.response.close();
      });
      final client = QuoteGatewayClient(
        config: QuoteGatewayConfig(
          enabled: true,
          endpoint: 'http://${server.address.host}:${server.port}',
        ),
      );
      try {
        await client.fetch(['HK-1810']);
        fail('应抛出 QuoteGatewayException');
      } on QuoteGatewayException catch (error) {
        expect(error.statusCode, 400);
        expect(error.message, contains('Invalid HK symbol: HK-1810'));
      }
    });

    test('自定义 httpGet 的网关异常原样向上抛出', () async {
      final client = QuoteGatewayClient(
        config: config(),
        httpGet: (uri, headers) async =>
            throw const QuoteGatewayException('行情网关请求失败', statusCode: 502),
      );
      expect(
        () => client.fetch(['SH-600519']),
        throwsA(isA<QuoteGatewayException>()),
      );
    });

    test('未配置时不发请求', () async {
      final client = QuoteGatewayClient(config: const QuoteGatewayConfig());
      expect(
        () => client.fetch(['SH-600519']),
        throwsA(isA<QuoteGatewayException>()),
      );
      expect(await client.fetch(const []), isA<QuoteFetchResult>());
    });
  });

  group('行情网关异常与容错边界', () {
    test('非 JSON 文本与 JSON 数组响应抛出结构化错误', () async {
      for (final body in ['not json', '[]', 'null', '"text"']) {
        final client = QuoteGatewayClient(
          config: config(),
          httpGet: (uri, headers) async => body,
        );
        try {
          await client.fetch(['SH-600519']);
          fail('应拒绝非对象响应: $body');
        } on QuoteGatewayException catch (error) {
          expect(error, isA<CoreStructuredError>());
          expect(
            (error as CoreStructuredError).coreError.code,
            CoreErrorCode.quoteResponseNotJsonObject,
            reason: body,
          );
        }
      }
    });

    test('坏字段类型不会拖垮整批或抛出未捕获异常', () async {
      final client = QuoteGatewayClient(
        config: config(),
        httpGet: (uri, headers) async => jsonEncode({
          'asOf': 123,
          'quotes': [
            'not-a-map',
            {'symbol': 123, 'price': '1', 'currency': 'CNY', 'date': '2026-12-11'},
            {
              'symbol': 'SH-600519',
              'price': '1700',
              'currency': 'CNY',
              'date': '2026-12-11',
            },
          ],
          'errors': [
            'not-a-map',
            {'symbol': 123, 'reason': 'x'},
            {'symbol': 'FUND-000001', 'reason': 42},
            {'symbol': 'FUND-000002', 'reason': '  '},
          ],
          'meta': {'latencyMs': 'slow'},
        }),
      );
      final result = await client.fetch(['SH-600519']);
      expect(result.quotes.keys, ['SH-600519']);
      expect(result.errors, {
        'FUND-000001': 'unknown',
        'FUND-000002': 'unknown',
      });
      expect(result.asOf, isNull);
      expect(result.latencyMs, isNull);
      expect(result.isEmpty, isFalse);
    });

    test('不同原始写法归一化为同一请求代码并映射回所有原始键', () async {
      Uri? requested;
      final client = QuoteGatewayClient(
        config: config(),
        httpGet: (uri, headers) async {
          requested = uri;
          return jsonEncode({
            'quotes': [
              {
                'symbol': 'HK-01810',
                'price': '40',
                'currency': 'HKD',
                'date': '2026-12-11',
              },
            ],
          });
        },
      );
      final result = await client.fetch([
        ' HK-1810 ',
        'hk-01810',
        '',
        'HK-1810',
      ]);
      expect(requested!.queryParameters['symbols'], 'HK-01810');
      expect(result.quotes.keys, containsAll(['HK-1810', 'hk-01810']));
      expect(result.quotes.values, hasLength(2));
      expect(result.quotes['HK-1810']!.price.toPlainString(), '40');
      expect(result.quotes['hk-01810']!.price.toPlainString(), '40');
    });

    test('QuoteFetchResult.isEmpty 与默认字段', () {
      expect(const QuoteFetchResult().isEmpty, isTrue);
      expect(
        QuoteFetchResult(
          quotes: {
            'A': GatewayQuote(
              symbol: 'A',
              name: 'A',
              price: Decimal.fromInt(0),
              currency: 'CNY',
              date: '2026-01-01',
              source: 'x',
            ),
          },
        ).isEmpty,
        isFalse,
      );
      expect(
        const QuoteFetchResult(errors: {'A': 'request_failed'}).isEmpty,
        isFalse,
      );
    });

    test('GatewayQuote 缺失字段与非法日期返回结构化 FormatException', () {
      final missing = () {
        try {
          GatewayQuote.fromJson(const {'symbol': 'A', 'price': '1'});
        } on Object catch (error) {
          return error;
        }
        fail('应抛出 FormatException');
      }();
      expect(missing, isA<FormatException>());
      expect(
        (missing as CoreStructuredError).coreError.code,
        CoreErrorCode.quoteMissingFields,
      );

      final badDate = () {
        try {
          GatewayQuote.fromJson(const {
            'symbol': 'A',
            'price': '1',
            'currency': 'CNY',
            'date': '2026-02-30',
          });
        } on Object catch (error) {
          return error;
        }
        fail('应抛出 FormatException');
      }();
      expect(
        (badDate as CoreStructuredError).coreError.code,
        CoreErrorCode.quoteInvalidDate,
      );
    });
  });
}
