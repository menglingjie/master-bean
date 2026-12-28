import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/ledger_session.dart';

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
  });
}
