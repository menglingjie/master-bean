import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/l10n/app_localizations.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean/ui/widgets/account_name_editor.dart';
import 'package:master_bean_core/master_bean_core.dart';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxSteps = 100,
}) async {
  for (var i = 0; i < maxSteps && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  group('英文界面 LLM 一句话记账与账户命名', () {
    testWidgets('英文界面显示英文脱敏失败提示并允许仅本次发送原文', (tester) async {
      final controller = LedgerController()..newLedger();
      final draft = Transaction(
        date: '2026-12-25',
        narration: 'Salary',
        postings: [
          Posting('Assets:Cash', Amount(Decimal.parse('2000'), 'CNY')),
          const Posting('Income:Salary'),
        ],
      );
      final issues = LlmAmountMasker.mask('salary 2k').issues;
      var calls = 0;
      await tester.pumpWidget(
        MasterBeanApp(
          locale: const Locale('en'),
          controller: controller,
          llmParser: (input) async {
            calls++;
            if (calls < 3) throw LlmAmountMaskingException(issues);
            return LlmEntryDraft(transaction: draft);
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai_entry')));
      await tester.pumpAndSettle();
      expect(find.text('Quick entry'), findsOneWidget);
      expect(find.text('lunch 35'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('llm_input')), 'salary 2k');
      await tester.tap(find.byKey(const Key('llm_generate')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('llm_mask_dialog')), findsOneWidget);
      expect(
        find.text('Paused: some content could not be masked safely'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Letter "k" after a number is not supported'),
        findsOneWidget,
      );
      expect(
        find.text('Your description has not been sent to the LLM yet.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('llm_mask_edit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('llm_mask_dialog')), findsNothing);
      await tester.tap(find.byKey(const Key('llm_generate')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('llm_mask_dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('llm_mask_send_raw')));
      await tester.pumpAndSettle();
      expect(calls, 3);
      expect(find.byKey(const Key('editor_narration')), findsOneWidget);
    });

    testWidgets('英文界面未配置 LLM 时展示英文结构化错误', (tester) async {
      final tmp = Directory.systemTemp.createTempSync('llm_lang_ui');
      final oldConfig = AppConfig.configPathOverride;
      AppConfig.configPathOverride = '${tmp.path}/config.json';
      addTearDown(() {
        AppConfig.configPathOverride = oldConfig;
        tmp.deleteSync(recursive: true);
      });

      final controller = LedgerController()..newLedger();
      await tester.pumpWidget(
        MasterBeanApp(locale: const Locale('en'), controller: controller),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai_entry')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('llm_input')), 'lunch 35');
      await tester.tap(find.byKey(const Key('llm_generate')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'LLM is not configured. Set the API URL and model in Settings first.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('英文界面展示英文 LLM 连接错误', (tester) async {
      final controller = LedgerController()..newLedger();
      await tester.pumpWidget(
        MasterBeanApp(
          locale: const Locale('en'),
          controller: controller,
          llmParser: (input) async => throw CodedStateError(
            const CoreError(CoreErrorCode.llmConnectionFailed, {
              'detail': 'boom',
            }),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai_entry')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('llm_input')), 'lunch 35');
      await tester.tap(find.byKey(const Key('llm_generate')));
      await tester.pumpAndSettle();
      expect(
        find.text('Cannot connect to LLM service: boom'),
        findsOneWidget,
      );
    });

    testWidgets('英文界面一句话记账向 LLM 发送英文 prompt 与脱敏输入', (tester) async {
      final oldHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
        HttpOverrides.global = oldHttpOverrides;
      });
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
                    '{"date":"2026-12-25","narration":"Lunch","postings":['
                    '{"account":"Expenses:Food","amount":"__MB_AMOUNT_1__",'
                    '"currency":"CNY"},'
                    '{"account":"Assets:Cash","amount":null}]}'
              }
            }
          ],
        }));
        await request.response.close();
      });
      final tmp = Directory.systemTemp.createTempSync('llm_lang_ui_send');
      final oldConfig = AppConfig.configPathOverride;
      final configPath = '${tmp.path}/config.json';
      AppConfig.configPathOverride = configPath;
      LlmConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: '',
        model: 'test-model',
      ).save(path: configPath);
      addTearDown(() {
        AppConfig.configPathOverride = oldConfig;
        tmp.deleteSync(recursive: true);
      });

      final controller = LedgerController()..newLedger();
      await tester.pumpWidget(
        MasterBeanApp(locale: const Locale('en'), controller: controller),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai_entry')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('llm_input')), 'lunch 35');
      await tester.tap(find.byKey(const Key('llm_generate')));
      await _pumpUntil(
        tester,
        () => find.byKey(const Key('editor_narration')).evaluate().isNotEmpty,
      );
      expect(requests, hasLength(1));
      final messages = requests.single['messages'] as List<dynamic>;
      final system = messages[0]['content'] as String;
      expect(system, contains('double-entry bookkeeping (beancount) assistant'));
      expect(system, contains('Current date:'));
      expect(messages[1]['content'], 'lunch __MB_AMOUNT_1__');
      // 响应中的占位符已在本地还原为真实金额。
      final narration = tester.widget<TextField>(
        find.byKey(const Key('editor_narration')),
      );
      expect(narration.controller!.text, 'Lunch');
    });

    testWidgets('英文界面账户命名向 LLM 发送英文 prompt', (tester) async {
      final oldHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
        HttpOverrides.global = oldHttpOverrides;
      });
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
                    '{"account":"Expenses:Food:Coffee","name":"Coffee"}'
              }
            }
          ],
        }));
        await request.response.close();
      });
      final tmp = Directory.systemTemp.createTempSync('llm_lang_name_ui');
      final oldConfig = AppConfig.configPathOverride;
      final configPath = '${tmp.path}/config.json';
      AppConfig.configPathOverride = configPath;
      LlmConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: '',
        model: 'test-model',
      ).save(path: configPath);
      addTearDown(() {
        AppConfig.configPathOverride = oldConfig;
        tmp.deleteSync(recursive: true);
      });

      final controller = TextEditingController();
      addTearDown(controller.dispose);
      String? alias;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: AccountNameEditor(
                controller: controller,
                accounts: const [],
                onAliasSuggested: (value) => alias = value,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('account_ai_toggle')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('account_ai_input')),
        'coffee near office',
      );
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('account_ai_generate')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('account_ai_generate')));
      await _pumpUntil(tester, () => alias != null);
      expect(requests, hasLength(1));
      final messages = requests.single['messages'] as List<dynamic>;
      final system = messages[0]['content'] as String;
      expect(system, contains('account naming assistant'));
      expect(system, contains('English alias'));
      expect(messages[1]['content'], 'coffee near office');
      expect(controller.text, 'Expenses:Food:Coffee');
      expect(alias, 'Coffee');
    });
  });
}
