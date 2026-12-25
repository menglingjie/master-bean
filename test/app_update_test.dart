import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/app_update.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  setUp(() => AppLogger.instance.configure(enabled: false));

  String releaseJson({
    String tag = 'v0.7.0',
    String? url =
        'https://github.com/menglingjie/master-bean/releases/tag/v0.7.0',
    String? body,
  }) => jsonEncode({
    'tag_name': tag,
    'name': 'MasterBean $tag',
    'body': body ?? '- 支持自动检查更新\n- 修复若干问题',
    'html_url': url,
  });

  group('AppUpdateChecker', () {
    test('最新正式版高于当前版本时返回更新信息', () async {
      Uri? requestedUri;
      final checker = AppUpdateChecker(
        currentVersion: '0.6.0',
        httpGet: (uri) async {
          requestedUri = uri;
          return releaseJson();
        },
      );

      final result = await checker.check();

      expect(requestedUri, AppUpdateChecker.defaultEndpoint);
      expect(result, isNotNull);
      expect(result!.currentVersion, '0.6.0');
      expect(result.release.tagName, 'v0.7.0');
      expect(result.release.title, 'MasterBean v0.7.0');
      expect(result.release.notes, contains('自动检查更新'));
      expect(
        result.release.url.toString(),
        'https://github.com/menglingjie/master-bean/releases/tag/v0.7.0',
      );
    });

    test('同版或服务端版本更旧时不提示', () async {
      for (final tag in ['v0.6.0', '0.5.9']) {
        final checker = AppUpdateChecker(
          currentVersion: '0.6.0',
          httpGet: (_) async => releaseJson(tag: tag),
        );
        expect(await checker.check(), isNull, reason: tag);
      }
    });

    test('语义化版本正确处理预发布版本', () async {
      final stableChecker = AppUpdateChecker(
        currentVersion: '0.7.0-beta.1',
        httpGet: (_) async => releaseJson(tag: 'v0.7.0'),
      );
      expect(await stableChecker.check(), isNotNull);

      final betaChecker = AppUpdateChecker(
        currentVersion: '0.7.0',
        httpGet: (_) async => releaseJson(tag: 'v0.7.0-beta.2'),
      );
      expect(await betaChecker.check(), isNull);
    });

    test('下载地址无效时回退到 Releases 首页', () async {
      final checker = AppUpdateChecker(
        currentVersion: '0.6.0',
        httpGet: (_) async => releaseJson(url: 'file:///tmp/not-a-release'),
      );

      final result = await checker.check();

      expect(result!.release.url, AppUpdateChecker.releasesPage);
    });

    test('非法版本与响应会明确报错', () async {
      final badVersion = AppUpdateChecker(
        currentVersion: '0.6.0',
        httpGet: (_) async => releaseJson(tag: 'not-a-version'),
      );
      expect(badVersion.check(), throwsFormatException);

      final badResponse = AppUpdateChecker(
        currentVersion: '0.6.0',
        httpGet: (_) async => '[]',
      );
      expect(badResponse.check(), throwsFormatException);
    });

    test('非法响应携带结构化错误码并可本地化', () async {
      final checker = AppUpdateChecker(
        currentVersion: '0.6.0',
        httpGet: (_) async => '[]',
      );
      try {
        await checker.check();
        fail('应抛出 FormatException');
      } on FormatException catch (error) {
        expect(error, isA<CoreStructuredError>());
        expect(
          (error as CoreStructuredError).coreError.code,
          CoreErrorCode.githubReleaseNotJsonObject,
        );
        expect(
          formatCoreError(error, language: DataLanguage.en),
          'GitHub Release response is not a JSON object',
        );
      }
    });
  });

  group('自动更新提示', () {
    testWidgets('启动后发现新版本，展示版本号和发布说明', (tester) async {
      final checker = AppUpdateChecker(
        currentVersion: '0.6.0',
        httpGet: (_) async => releaseJson(),
      );
      await tester.pumpWidget(
        MasterBeanApp(
          locale: const Locale('zh'),
          controller: LedgerController(),
          updateChecker: checker,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('发现新版本'), findsOneWidget);
      expect(find.textContaining('当前版本：v0.6.0'), findsOneWidget);
      expect(find.textContaining('最新版本：v0.7.0'), findsOneWidget);
      expect(find.text('发布说明'), findsOneWidget);
      expect(find.textContaining('支持自动检查更新'), findsOneWidget);

      await tester.tap(find.byKey(const Key('update_later')));
      await tester.pumpAndSettle();
      expect(find.text('发现新版本'), findsNothing);
    });

    testWidgets('当前已是最新版时不弹窗', (tester) async {
      final checker = AppUpdateChecker(
        currentVersion: '0.6.0',
        httpGet: (_) async => releaseJson(tag: 'v0.6.0'),
      );
      await tester.pumpWidget(
        MasterBeanApp(
          locale: const Locale('zh'),
          controller: LedgerController(),
          updateChecker: checker,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('发现新版本'), findsNothing);
    });

    testWidgets('窄屏与长篇发布说明使用可滚动对话框', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final checker = AppUpdateChecker(
        currentVersion: '0.6.0',
        httpGet: (_) async => releaseJson(
          body: List.generate(80, (i) => '${i + 1}. 一项更新说明').join('\n'),
        ),
      );
      await tester.pumpWidget(
        MasterBeanApp(
          locale: const Locale('zh'),
          controller: LedgerController(),
          updateChecker: checker,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('发现新版本'), findsOneWidget);
      expect(find.byKey(const Key('update_download')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('检查失败不影响应用启动', (tester) async {
      final checker = AppUpdateChecker(
        currentVersion: '0.6.0',
        httpGet: (_) async => throw const FormatException('bad response'),
      );
      await tester.pumpWidget(
        MasterBeanApp(
          locale: const Locale('zh'),
          controller: LedgerController(),
          updateChecker: checker,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('发现新版本'), findsNothing);
      expect(find.byKey(const Key('settings')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
