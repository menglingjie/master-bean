import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/ledger_session.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  group('LedgerSession', () {
    late Directory tempDir;
    late LastLedgerStore store;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('master_bean_session_test');
      store = LastLedgerStore(file: File('${tempDir.path}/last_ledger.json'));
    });

    tearDown(() {
      tempDir.deleteSync(recursive: true);
    });

    test('启动时自动恢复上次账本', () async {
      final ledgerFile = File('${tempDir.path}/main.bean');
      ledgerFile.writeAsStringSync(
        '2026-01-01 open Assets:Cash CNY\n'
        '2026-01-02 * "午餐"\n'
        '  Expenses:Food  35 CNY\n'
        '  Assets:Cash  -35 CNY\n',
      );
      store.save(LastLedgerLocation(path: ledgerFile.path));

      final controller = LedgerController();
      final session = LedgerSession(controller: controller, store: store);
      addTearDown(session.dispose);

      final error = await session.restore();

      expect(error, isNull);
      expect(controller.filePath, ledgerFile.path);
      expect(controller.doc.transactions, hasLength(1));
      expect(controller.doc.transactions.single.txn.narration, '午餐');
    });

    test('切换账本后更新上次账本记录', () async {
      final first = File('${tempDir.path}/first.bean')
        ..writeAsStringSync('2026-01-01 open Assets:Cash CNY\n');
      final second = File('${tempDir.path}/second.bean')
        ..writeAsStringSync('2026-01-01 open Assets:Bank CNY\n');
      store.save(LastLedgerLocation(path: first.path));

      final controller = LedgerController();
      final session = LedgerSession(controller: controller, store: store);
      addTearDown(session.dispose);
      await session.restore();

      controller.open(second.path);

      expect(store.load().path, second.path);
    });

    test('新建账本后清除上次账本记录', () async {
      final ledgerFile = File('${tempDir.path}/main.bean')
        ..writeAsStringSync('2026-01-01 open Assets:Cash CNY\n');
      store.save(LastLedgerLocation(path: ledgerFile.path));

      final controller = LedgerController();
      final session = LedgerSession(controller: controller, store: store);
      addTearDown(session.dispose);
      await session.restore();

      controller.newLedger(withDefaultAccounts: false);

      expect(store.load().isEmpty, isTrue);
    });

    test('上次账本不存在时返回错误且不抛出异常', () async {
      final missing = '${tempDir.path}/missing.bean';
      store.save(LastLedgerLocation(path: missing));

      final controller = LedgerController();
      final session = LedgerSession(controller: controller, store: store);
      addTearDown(session.dispose);

      final error = await session.restore();

      expect(error, isNotNull);
      expect(controller.filePath, isNull);
      expect(controller.doc.transactions, isEmpty);
    });

    test('无 URI 读取器时返回结构化 UnsupportedError', () async {
      final uri = Uri.parse('content://com.android.externalstorage/x');
      store.save(LastLedgerLocation(uri: uri, displayName: 'me.bean'));
      final controller = LedgerController();
      final session = LedgerSession(controller: controller, store: store);
      addTearDown(session.dispose);

      final error = await session.restore();

      expect(error, isA<UnsupportedError>());
      expect(error, isA<CoreStructuredError>());
      expect(
        (error as CoreStructuredError).coreError.code,
        CoreErrorCode.unsupportedUriLedgerRestore,
      );
      expect((error as UnsupportedError).message, '当前平台不支持恢复 URI 账本');
      expect(
        formatCoreError(error, language: DataLanguage.en),
        'This platform does not support restoring URI ledgers',
      );
    });

    test('通过 URI 读取器恢复 Android SAF 账本', () async {
      final uri = Uri.parse(
        'content://com.android.externalstorage.documents/document/primary%3Ame.bean',
      );
      store.save(LastLedgerLocation(uri: uri, displayName: 'me.bean'));

      final controller = LedgerController();
      final session = LedgerSession(
        controller: controller,
        store: store,
        readUri: (requested) async {
          expect(requested, uri);
          return (text: '2026-01-01 open Assets:Cash CNY\n', name: 'me.bean');
        },
      );
      addTearDown(session.dispose);

      final error = await session.restore();

      expect(error, isNull);
      expect(controller.filePath, isNull);
      expect(controller.contentUri, uri);
      expect(controller.displayName, 'me.bean');
      expect(controller.accounts, hasLength(1));
    });

    test('通过书签读取器恢复 iOS 原地账本并保存刷新后的书签', () async {
      store.save(
        const LastLedgerLocation(iosBookmark: 'b2xk', displayName: 'me.bean'),
      );

      final controller = LedgerController();
      final session = LedgerSession(
        controller: controller,
        store: store,
        readBookmark: (requested) async {
          expect(requested, 'b2xk');
          return (
            text: '2026-01-01 open Assets:Cash CNY\n',
            name: 'me.bean',
            bookmark: 'bmV3',
          );
        },
      );
      addTearDown(session.dispose);

      final error = await session.restore();

      expect(error, isNull);
      expect(controller.filePath, isNull);
      expect(controller.contentUri, isNull);
      expect(controller.iosBookmark, 'bmV3');
      expect(controller.displayName, 'me.bean');
      expect(controller.accounts, hasLength(1));
      expect(store.load().iosBookmark, 'bmV3');
    });

    test('无书签读取器时恢复 iOS 账本返回错误', () async {
      store.save(const LastLedgerLocation(iosBookmark: 'b2xk'));

      final controller = LedgerController();
      final session = LedgerSession(controller: controller, store: store);
      addTearDown(session.dispose);

      final error = await session.restore();

      expect(error, isA<UnsupportedError>());
      expect(error, isA<CoreStructuredError>());
      expect(
        (error as CoreStructuredError).coreError.code,
        CoreErrorCode.unsupportedIosBookmarkLedgerRestore,
      );
      expect(
        formatCoreError(error, language: DataLanguage.en),
        'This platform does not support restoring iOS bookmark ledgers',
      );
      expect(controller.iosBookmark, isNull);
    });

    test('上次账本记录保留 iOS 书签字段', () {
      store.save(
        const LastLedgerLocation(
          iosBookmark: 'Ym9vaw==',
          displayName: 'me.bean',
        ),
      );

      final loaded = store.load();

      expect(loaded.iosBookmark, 'Ym9vaw==');
      expect(loaded.displayName, 'me.bean');
      expect(loaded.isEmpty, isFalse);
    });

    test('状态文件损坏时按没有上次账本处理', () {
      final file = File('${tempDir.path}/last_ledger.json');
      file.writeAsStringSync('{not-json');

      expect(store.load().isEmpty, isTrue);
    });

    test('LastLedgerLocation 序列化与容错解析', () {
      final location = LastLedgerLocation.fromJson(const {
        'path': '',
        'uri': 'content://docs/me.bean',
        'displayName': '  我的账本.bean  ',
      });
      expect(location.path, isNull);
      expect(location.uri, Uri.parse('content://docs/me.bean'));
      expect(location.displayName, '我的账本.bean');
      expect(location.isEmpty, isFalse);

      final json = location.toJson();
      expect(json['version'], 1);
      expect(json.containsKey('path'), isFalse);
      expect(json['displayName'], '我的账本.bean');

      final empty = LastLedgerLocation.fromJson(const {
        'path': 123,
        'uri': '',
        'displayName': '   ',
      });
      expect(empty.isEmpty, isTrue);
      expect(empty.displayName, isNull);

      final same = LastLedgerLocation(
        uri: Uri.parse('content://docs/me.bean'),
        displayName: '我的账本.bean',
      );
      expect(location.hasSameTarget(same), isTrue);
      expect(
        location.hasSameTarget(
          LastLedgerLocation(
            uri: Uri.parse('content://docs/other.bean'),
            displayName: '我的账本.bean',
          ),
        ),
        isFalse,
      );
    });

    test('URI 读取失败时返回错误且不抛出，并记录日志', () async {
      final uri = Uri.parse('content://docs/missing.bean');
      store.save(LastLedgerLocation(uri: uri, displayName: 'missing.bean'));
      final controller = LedgerController();
      final session = LedgerSession(
        controller: controller,
        store: store,
        readUri: (requested) async => throw StateError('读取失败'),
      );
      addTearDown(session.dispose);

      final error = await session.restore();
      expect(error, isA<StateError>());
      expect(controller.filePath, isNull);
      expect(controller.doc.entries, isNotEmpty);
    });

    test('URI 读取器未返回名称时保留上次显示名', () async {
      final uri = Uri.parse('content://docs/me.bean');
      store.save(LastLedgerLocation(uri: uri, displayName: 'fallback.bean'));
      final controller = LedgerController();
      final session = LedgerSession(
        controller: controller,
        store: store,
        readUri: (requested) async =>
            (text: '2026-01-01 open Assets:Cash CNY\n', name: ''),
      );
      addTearDown(session.dispose);

      expect(await session.restore(), isNull);
      expect(controller.displayName, 'fallback.bean');
      expect(controller.contentUri, uri);
    });

    test('状态文件不可写时保存静默失败不抛异常', () {
      final dirAsFile = Directory('${tempDir.path}/as_dir')..createSync();
      final brokenStore = LastLedgerStore(file: File(dirAsFile.path));
      expect(
        () => brokenStore.save(const LastLedgerLocation(path: '/tmp/a.bean')),
        returnsNormally,
      );
    });
  });
}
