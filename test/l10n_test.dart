import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/l10n/app_localizations.dart';
import 'package:master_bean/l10n/error_l10n.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/locale_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  test('AppLocalizations 中文返回原文，英文查表并支持占位符与单复数', () {
    const zh = AppLocalizations(Locale('zh'));
    const en = AppLocalizations(Locale('en'));

    expect(zh.tr('保存'), '保存');
    expect(en.tr('保存'), 'Save');
    expect(en.tr('不存在的文案'), '不存在的文案');

    expect(zh.tf('共 {n} 笔', {'n': 3}), '共 3 笔');
    expect(en.tf('共 {n} 笔', {'n': 3}), '共 3 笔');
  });

  testWidgets('MaterialApp 注册 delegate 后英文文案生效', (tester) async {
    var text = '';
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            text = context.tr('保存');
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(text, 'Save');
  });

  testWidgets('无本地化 delegate 时组件回退中文', (tester) async {
    var text = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            text = context.tr('保存');
            return const SizedBox();
          },
        ),
      ),
    );
    expect(text, '保存');
  });

  testWidgets('英文界面显示翻译后的导航、记账编辑器与设置页文案', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('en'), controller: controller),
    );
    await tester.pumpAndSettle();

    expect(find.text('Transactions'), findsOneWidget);
    expect(find.text('Accounts'), findsOneWidget);
    expect(find.text('Investments'), findsOneWidget);
    expect(find.text('Reports'), findsOneWidget);

    await tester.tap(find.byKey(const Key('add_txn')));
    await tester.pumpAndSettle();
    expect(find.text('Add transaction'), findsWidgets);
    expect(find.text('Amount'), findsWidgets);
    expect(find.text('Postings'), findsOneWidget);
    expect(find.text('Date YYYY-MM-DD'), findsOneWidget);
    expect(find.text('Post'), findsOneWidget);

    await tester.tap(find.byKey(const Key('editor_cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings')));
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Interface language'), findsOneWidget);
    expect(find.text('English'), findsWidgets);
  });

  testWidgets('英文界面可浏览账户、投资与报表面板', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('en'), controller: controller),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Accounts'));
    await tester.pumpAndSettle();
    expect(find.text('Assets'), findsOneWidget);
    expect(find.text('Liabilities'), findsOneWidget);
    expect(find.text('Add account'), findsOneWidget);

    await tester.tap(find.byKey(const Key('add_account')));
    await tester.pumpAndSettle();
    expect(find.text('Regular account'), findsOneWidget);
    expect(find.text('Investment platform'), findsWidgets);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Investments'));
    await tester.pumpAndSettle();
    expect(find.text('Portfolio'), findsOneWidget);
    expect(find.text('Total cost'), findsOneWidget);

    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    expect(find.text('Balance sheet'), findsOneWidget);
    expect(find.text('Cash flow'), findsOneWidget);
    expect(find.text('Trial balance'), findsOneWidget);
  });

  testWidgets('英文界面买证券表单的成交价标签已翻译', (tester) async {
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('en'), controller: controller),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Investments'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buy_investment')));
    await tester.pumpAndSettle();

    final priceField = tester.widget<TextField>(
      find.byKey(const Key('investment_price')),
    );
    expect(priceField.decoration?.labelText, 'Trade price (CNY)');
    expect(find.textContaining('成交价'), findsNothing);
  });

  testWidgets('设置页切换语言即时生效并写入配置', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('locale_ui_test');
    final old = AppConfig.configPathOverride;
    final oldLogDir = LogConfig.directoryOverride;
    final path = '${tmp.path}/config.json';
    AppConfig.configPathOverride = path;
    LogConfig.directoryOverride = '${tmp.path}/logs';
    const LocaleConfig(language: LocaleConfig.chinese).save(path: path);
    AppLogger.instance.configure(enabled: false);
    addTearDown(() {
      AppConfig.configPathOverride = old;
      LogConfig.directoryOverride = oldLogDir;
      AppLogger.instance.configure(enabled: false);
      tmp.deleteSync(recursive: true);
    });

    final localeController = LocaleController();
    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(
      MasterBeanApp(controller: controller, localeController: localeController),
    );
    await tester.pumpAndSettle();
    expect(find.text('交易'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('locale_language')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('llm_settings_save')));
    await tester.pumpAndSettle();

    expect(localeController.locale, const Locale('en'));
    expect(find.text('Transactions'), findsOneWidget);
    expect(find.text('交易'), findsNothing);
    expect(LocaleConfig.load(path: path).language, LocaleConfig.english);
  });

  testWidgets('英文界面按结构化错误码翻译 core 错误、警告与脱敏提示', (tester) async {
    var dateError = '';
    var currencyError = '';
    var maskIssue = '';
    var maskError = '';
    var warning = '';
    var legacyFallback = '';
    var unknownFallback = '';
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            dateError = context.localizeError(
              CodedArgumentError(
                const CoreError(CoreErrorCode.invalidDate, {
                  'date': '2026-01-01',
                }),
              ),
            );
            currencyError = context.localizeError(
              CodedStateError(
                const CoreError(CoreErrorCode.accountNotOpen, {
                  'account': 'Assets:Cash',
                }),
              ),
            );
            maskIssue = context.localizeMaskIssue(
              const LlmMaskIssue(
                kind: LlmMaskIssueKind.unrecognizedAmount,
                snippet: '三十五元',
                error: CoreError(CoreErrorCode.maskChineseAmountUnsupported, {
                  'value': '三十五元',
                }),
              ),
            );
            maskError = context.localizeError(
              const LlmAmountMaskingException([
                LlmMaskIssue(
                  kind: LlmMaskIssueKind.unsupportedAmountUnit,
                  snippet: '2万',
                  error: CoreError(
                    CoreErrorCode.maskUnsupportedAmountNotation,
                    {'value': '2万'},
                  ),
                ),
                LlmMaskIssue(
                  kind: LlmMaskIssueKind.unrecognizedAmount,
                  snippet: '三十五元',
                  error: CoreError(CoreErrorCode.maskChineseAmountUnsupported, {
                    'value': '三十五元',
                  }),
                ),
              ]),
            );
            warning = context.localizeCoreError(
              const CoreError(CoreErrorCode.holdingSaleCostCurrencyMismatch, {
                'date': '2026-02-01',
                'account': 'Assets:Investments:IB:AAPL',
                'currency': 'CNY',
              }),
            );
            // 未迁移的旧中文文案不再通过正则匹配翻译，原样保留信息。
            legacyFallback = context.localizeError(
              ArgumentError('非法日期: 2026-01-01'),
            );
            unknownFallback = context.localizeError(Exception('boom'));
            return const SizedBox();
          },
        ),
      ),
    );
    expect(dateError, 'Invalid date: 2026-01-01');
    expect(currencyError, 'Account not open: Assets:Cash');
    expect(
      maskIssue,
      'Chinese amount "三十五元" is not supported for automatic masking',
    );
    expect(
      maskError,
      'Amount masking incomplete: Amount "2万" is not supported for restoration; '
      'Chinese amount "三十五元" is not supported for automatic masking',
    );
    expect(
      warning,
      '2026-02-01 Assets:Investments:IB:AAPL sell/transfer cost currency CNY '
      'differs from existing lot currencies; holdings were not reduced and '
      'realized P&L was not calculated',
    );
    expect(legacyFallback, '非法日期: 2026-01-01');
    expect(unknownFallback, 'Exception: boom');
  });

  testWidgets('英文界面按结构化错误翻译 LLM 与英文脱敏提示', (tester) async {
    var notConfigured = '';
    var maskIssue = '';
    var maskError = '';
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            notConfigured = context.localizeError(
              CodedStateError(
                const CoreError(CoreErrorCode.llmNotConfigured),
              ),
            );
            final issue = LlmAmountMasker.mask('salary 2k').issues.single;
            maskIssue = context.localizeMaskIssue(issue);
            maskError = context.localizeError(
              LlmAmountMaskingException([issue]),
            );
            return const SizedBox();
          },
        ),
      ),
    );
    expect(
      notConfigured,
      'LLM is not configured. Set the API URL and model in Settings first.',
    );
    expect(
      maskIssue,
      'Letter "k" after a number is not supported for conversion',
    );
    expect(
      maskError,
      'Amount masking incomplete: Letter "k" after a number is not supported '
      'for conversion',
    );
  });

  testWidgets('中文界面结构化错误保持中文文案且未知错误明确回退', (tester) async {
    var dateError = '';
    var warning = '';
    var maskIssue = '';
    var unknownFallback = '';
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            dateError = context.localizeError(
              CodedArgumentError(
                const CoreError(CoreErrorCode.invalidDate, {
                  'date': '2026-01-01',
                }),
              ),
            );
            warning = context.localizeCoreError(
              const CoreError(CoreErrorCode.holdingSaleCostCurrencyMismatch, {
                'date': '2026-02-01',
                'account': 'Assets:Investments:IB:AAPL',
                'currency': 'CNY',
              }),
            );
            maskIssue = context.localizeMaskIssue(
              const LlmMaskIssue(
                kind: LlmMaskIssueKind.unrecognizedAmount,
                snippet: '三十五元',
                error: CoreError(CoreErrorCode.maskChineseAmountUnsupported, {
                  'value': '三十五元',
                }),
              ),
            );
            unknownFallback = context.localizeError(StateError('未知状态'));
            return const SizedBox();
          },
        ),
      ),
    );
    expect(dateError, '非法日期: 2026-01-01');
    expect(
      warning,
      '2026-02-01 Assets:Investments:IB:AAPL 卖出/转出成本币种 CNY '
      '与现有持仓批次币种不一致，未扣减持仓或计算已实现收益',
    );
    expect(maskIssue, '中文金额“三十五元”暂不支持自动处理');
    expect(unknownFallback, '未知状态');
  });

  test('LocaleController 固定模式切换语言并通知监听者', () {
    final controller = LocaleController.fixed(const Locale('zh'));
    var notified = 0;
    controller.addListener(() => notified++);
    expect(controller.locale, const Locale('zh'));
    controller.setLanguage(LocaleConfig.english);
    expect(controller.locale, const Locale('en'));
    expect(notified, 1);
    controller.setLanguage(LocaleConfig.english);
    expect(notified, 1);
  });

  test('LocaleController 默认读取统一配置并保存切换', () {
    final tmp = Directory.systemTemp.createTempSync('locale_controller_test');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final path = '${tmp.path}/config.json';
    LocaleConfig.configPathOverride = path;
    addTearDown(() => LocaleConfig.configPathOverride = null);

    final controller = LocaleController();
    expect(controller.locale, isNull);
    controller.setLanguage(LocaleConfig.english);
    expect(controller.locale, const Locale('en'));
    expect(LocaleConfig.load(path: path).language, LocaleConfig.english);
  });

  test('controller 错误携带结构化错误码并可按英文本地化', () {
    final controller = LedgerController();
    Object? caught;
    try {
      controller.addBroker(date: '2026-01-01', code: '华泰', name: '华泰');
    } on Object catch (error) {
      caught = error;
    }
    expect(caught, isA<ArgumentError>());
    expect(caught, isA<CoreStructuredError>());
    final structured = caught! as CoreStructuredError;
    expect(structured.coreError.code, CoreErrorCode.invalidBrokerCode);
    expect(
      formatCoreError(caught, language: DataLanguage.en),
      'Platform code must start with a letter and contain only letters, digits, '
      'and hyphens',
    );
  });
}
