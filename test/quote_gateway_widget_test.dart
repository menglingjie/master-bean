import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean_core/master_bean_core.dart';

const commodity = 'SH-600519';

QuoteGatewayClient fakeGateway(Map<String, dynamic> Function(Uri uri) body) =>
    QuoteGatewayClient(
      config: const QuoteGatewayConfig(
        enabled: true,
        endpoint: 'https://quote.test',
      ),
      httpGet: (uri, headers) async => jsonEncode(body(uri)),
    );

LedgerController buildController() {
  final controller = LedgerController();
  controller.addBroker(date: '2026-01-01', code: 'HTZQ', name: '华泰证券');
  controller.addSecurity(
    date: '2026-01-01',
    brokerAccount: 'Assets:Investments:HTZQ',
    commodity: commodity,
    name: '贵州茅台',
    code: '600519',
    market: 'A',
    type: 'stock',
    quoteCurrency: 'CNY',
  );
  controller.addTransaction(
    buildBuy(
      date: '2026-01-05',
      securityAccount: 'Assets:Investments:HTZQ:$commodity',
      cashAccount: 'Assets:Investments:HTZQ:Cash',
      feeAccount: 'Expenses:Investments:Fees',
      commodity: commodity,
      units: Decimal.parse('100'),
      price: Decimal.parse('1500'),
      currency: 'CNY',
      fee: Decimal.parse('5'),
      narration: '买入 贵州茅台',
    ),
  );
  return controller;
}

Future<void> openUpdatePrices(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1200, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.tap(find.text('投资'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('investment_update_prices')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('从网络获取净值：填充表单并按源日期/来源写入', (tester) async {
    final controller = buildController();
    final gateway = fakeGateway((uri) => {
      'asOf': '2026-12-11',
      'quotes': [
        {
          'symbol': commodity,
          'name': '贵州茅台',
          'price': '1700.00',
          'currency': 'CNY',
          'date': '2026-12-11',
          'source': 'tencent',
          'stale': false,
          'fetchedAt': '2026-12-13T10:00:00+08:00',
        },
      ],
      'errors': [],
      'meta': {'latencyMs': 12},
    });
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), controller: controller, quoteGateway: gateway),
    );
    await openUpdatePrices(tester);

    await tester.tap(find.byKey(const Key('price_fetch_online')));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const Key('price_input_$commodity')),
    );
    expect(field.controller!.text, '1700.00');
    expect(find.byKey(const Key('price_online_$commodity')), findsOneWidget);

    await tester.tap(find.byKey(const Key('price_update_save')));
    await tester.pumpAndSettle();
    final price = controller.doc.prices.single;
    expect(price.date, '2026-12-11');
    expect(price.amount.number.compareTo(Decimal.parse('1700')), 0);
    expect(price.metadata['source'], 'tencent');
    expect(price.metadata['fetched_at'], '2026-12-13T10:00:00+08:00');
  });

  testWidgets('未配置网关地址时不显示“从网络获取”按钮', (tester) async {
    final previous = QuoteGatewayConfig.configPathOverride;
    QuoteGatewayConfig.configPathOverride =
        '/tmp/master-bean-test-missing/quotes.json';
    addTearDown(() => QuoteGatewayConfig.configPathOverride = previous);
    final controller = buildController();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await openUpdatePrices(tester);
    expect(find.byKey(const Key('price_fetch_online')), findsNothing);
  });

  testWidgets('非法日历日期不能保存，合法闰年日期通过', (tester) async {
    final previous = QuoteGatewayConfig.configPathOverride;
    QuoteGatewayConfig.configPathOverride =
        '/tmp/master-bean-test-missing/quotes.json';
    addTearDown(() => QuoteGatewayConfig.configPathOverride = previous);
    final controller = buildController();
    await tester.pumpWidget(MasterBeanApp(locale: const Locale('zh'), controller: controller));
    await openUpdatePrices(tester);

    await tester.enterText(
      find.byKey(const Key('price_input_$commodity')),
      '1600',
    );
    await tester.enterText(
      find.byKey(const Key('price_update_date')),
      '2026-02-30',
    );
    await tester.tap(find.byKey(const Key('price_update_save')));
    await tester.pumpAndSettle();

    expect(find.text('日期应为有效的 YYYY-MM-DD'), findsOneWidget);
    expect(controller.doc.prices, isEmpty);

    await tester.enterText(
      find.byKey(const Key('price_update_date')),
      '2024-02-29',
    );
    await tester.tap(find.byKey(const Key('price_update_save')));
    await tester.pumpAndSettle();

    expect(controller.doc.prices.single.date, '2024-02-29');
  });

  testWidgets('部分成功时显示“成功 N 项、失败 M 项”摘要', (tester) async {
    final controller = buildController();
    // 注入返回部分成功结果的网关（1 个成功、1 个失败）。
    final gateway = QuoteGatewayClient(
      config: const QuoteGatewayConfig(
        enabled: true,
        endpoint: 'https://quote.test',
      ),
      httpGet: (uri, headers) async => jsonEncode({
        'asOf': '2026-12-11',
        'quotes': [
          {
            'symbol': commodity,
            'name': '贵州茅台',
            'price': '1700.00',
            'currency': 'CNY',
            'date': '2026-12-11',
            'source': 'tencent',
          },
        ],
        'errors': [
          {'symbol': 'FUND-000001', 'reason': 'request_failed_502'},
        ],
      }),
    );
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), controller: controller, quoteGateway: gateway),
    );
    await openUpdatePrices(tester);
    await tester.tap(find.byKey(const Key('price_fetch_online')));
    await tester.pumpAndSettle();

    expect(find.text('已获取 1 项，1 项失败'), findsOneWidget);
    // 成功的行情仍被填充并展示来源。
    expect(find.byKey(const Key('price_online_$commodity')), findsOneWidget);
    // 失败项的错误行针对持仓之外的 symbol 不展示，但 summary 已计入失败数。
    expect(find.textContaining('获取行情失败'), findsNothing);
  });

  testWidgets('网关失败时只提示错误，仍可手动保存', (tester) async {
    final controller = buildController();
    final gateway = QuoteGatewayClient(
      config: const QuoteGatewayConfig(
        enabled: true,
        endpoint: 'https://quote.test',
      ),
      httpGet: (uri, headers) async =>
          throw const QuoteGatewayException('行情网关请求失败', statusCode: 502),
    );
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), controller: controller, quoteGateway: gateway),
    );
    await openUpdatePrices(tester);
    await tester.tap(find.byKey(const Key('price_fetch_online')));
    await tester.pumpAndSettle();
    expect(find.textContaining('获取行情失败'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('price_input_$commodity')),
      '1600',
    );
    await tester.tap(find.byKey(const Key('price_update_save')));
    await tester.pumpAndSettle();
    expect(controller.doc.prices.single.metadata['source'], 'manual');
  });
}
