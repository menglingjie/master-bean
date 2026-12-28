import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(
    'io.github.menglingjie.master_bean/ledger_file',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  Future<void> chooseLedgerMenu(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(const Key('ledger_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  Map<String, Object?> filePayload(
    String content, {
    String bookmark = 'Ym9vaw==',
    String name = 'main.bean',
  }) {
    return {
      'bookmark': bookmark,
      'name': name,
      'bytes': Uint8List.fromList(utf8.encode(content)),
    };
  }

  testWidgets('iOS 打开账本走原地书签通道并记录目标', (tester) async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      expect(call.method, 'open');
      return filePayload('2026-01-01 open Assets:Cash CNY\n');
    });

    final controller = LedgerController();
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), controller: controller),
    );
    await tester.pumpAndSettle();

    await chooseLedgerMenu(tester, 'open_ledger');

    expect(calls.map((call) => call.method), ['open']);
    expect(controller.iosBookmark, 'Ym9vaw==');
    expect(controller.displayName, 'main.bean');
    expect(controller.filePath, isNull);
    expect(controller.contentUri, isNull);
    expect(controller.accounts, hasLength(1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 打开账本拒绝非账本文件扩展名', (tester) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'open');
      return filePayload('not a ledger', bookmark: 'YmFk', name: 'photo.pdf');
    });

    final controller = LedgerController();
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), controller: controller),
    );
    await tester.pumpAndSettle();

    await chooseLedgerMenu(tester, 'open_ledger');

    expect(controller.iosBookmark, isNull);
    expect(controller.accounts, isEmpty);
    expect(
      find.textContaining('请选择 .bean、.beancount 或 .txt 账本文件'),
      findsOneWidget,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 记账后自动保存写回原书签文档', (tester) async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'open':
          return filePayload('2026-01-01 open Assets:Cash CNY\n');
        case 'write':
          return null;
      }
      throw StateError('unexpected ${call.method}');
    });

    final controller = LedgerController();
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), controller: controller),
    );
    await tester.pumpAndSettle();
    await chooseLedgerMenu(tester, 'open_ledger');

    controller.addAccount(
      date: '2026-01-02',
      account: 'Assets:Bank',
      currencies: const ['CNY'],
      name: '银行卡',
    );
    await tester.pump();
    await tester.pumpAndSettle();

    final write = calls.lastWhere((call) => call.method == 'write');
    expect(write.arguments['bookmark'], 'Ym9vaw==');
    final text = utf8.decode(write.arguments['bytes'] as Uint8List);
    expect(text, contains('2026-01-02 open Assets:Bank CNY'));
    expect(controller.dirty, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 保存菜单原地写回书签文档', (tester) async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'write') return null;
      throw StateError('unexpected ${call.method}');
    });

    final controller = LedgerController()
      ..autoSave = false
      ..openText(
        '2026-01-01 open Assets:Cash CNY\n',
        null,
        iosBookmark: 'Ym9vaw==',
        name: 'main.bean',
      );
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), controller: controller),
    );
    await tester.pumpAndSettle();

    controller.addAccount(date: '2026-01-02', account: 'Assets:Bank');
    await tester.pump();
    expect(controller.dirty, isTrue);

    await chooseLedgerMenu(tester, 'save_ledger');

    expect(calls.map((call) => call.method), ['write']);
    expect(calls.single.arguments['bookmark'], 'Ym9vaw==');
    expect(controller.dirty, isFalse);
    expect(controller.iosBookmark, 'Ym9vaw==');
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 另存为通过导出通道获取新书签', (tester) async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      expect(call.method, 'saveAs');
      expect(call.arguments['fileName'], 'main.bean');
      expect(call.arguments['bytes'], isA<Uint8List>());
      return {'bookmark': 'bmV3', 'name': 'new.bean'};
    });

    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), controller: controller),
    );
    await tester.pumpAndSettle();

    await chooseLedgerMenu(tester, 'save_as_ledger');

    expect(calls, hasLength(1));
    expect(controller.iosBookmark, 'bmV3');
    expect(controller.displayName, 'new.bean');
    expect(controller.filePath, isNull);
    expect(controller.dirty, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 回前台检测到外部修改时重新加载', (tester) async {
    var content = '2026-01-01 open Assets:Cash CNY\n';
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'read') {
        return filePayload(content);
      }
      throw StateError('unexpected ${call.method}');
    });

    final controller = LedgerController()
      ..openText(content, null, iosBookmark: 'Ym9vaw==', name: 'main.bean');
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), controller: controller),
    );
    await tester.pumpAndSettle();

    content =
        '2026-01-01 open Assets:Cash CNY\n'
        '2026-01-02 open Assets:Bank CNY\n';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(calls.where((call) => call.method == 'read'), hasLength(1));
    expect(controller.accounts, hasLength(2));
    expect(controller.iosBookmark, 'Ym9vaw==');
    expect(find.text('检测到账本文件已在其他应用中修改，已重新加载'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 回前台有未保存改动时只提示、不覆盖本地编辑', (tester) async {
    var content = '2026-01-01 open Assets:Cash CNY\n';
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'read');
      return filePayload(content, bookmark: 'bmV3');
    });

    final controller = LedgerController()
      ..autoSave = false
      ..openText(content, null, iosBookmark: 'Ym9vaw==', name: 'main.bean');
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), controller: controller),
    );
    await tester.pumpAndSettle();

    controller.addAccount(date: '2026-01-02', account: 'Assets:Bank');
    await tester.pump();
    content =
        '2026-01-01 open Assets:Cash CNY\n'
        '2026-01-02 open Assets:Other CNY\n';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    final accounts = controller.accounts.map((entry) => entry.account).toList();
    expect(accounts, contains('Assets:Bank'));
    expect(accounts, isNot(contains('Assets:Other')));
    expect(controller.dirty, isTrue);
    expect(controller.iosBookmark, 'Ym9vaw==');
    expect(find.text('检测到账本文件已在其他应用中修改；当前有未保存改动，未自动重新加载'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 回前台书签刷新且内容未变时静默更新书签', (tester) async {
    final content = '2026-01-01 open Assets:Cash CNY\n';
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'read');
      return filePayload(content, bookmark: 'bmV3');
    });

    final controller = LedgerController()
      ..openText(content, null, iosBookmark: 'Ym9vaw==', name: 'main.bean');
    await tester.pumpWidget(
      MasterBeanApp(locale: const Locale('zh'), controller: controller),
    );
    await tester.pumpAndSettle();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(controller.iosBookmark, 'bmV3');
    expect(find.text('检测到账本文件已在其他应用中修改，已重新加载'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
