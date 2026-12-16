import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/ledger_controller.dart';
import 'package:master_bean/main.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  Transaction lunchTxn() => Transaction(
        date: '2026-01-02',
        narration: '午餐',
        postings: [
          Posting('Expenses:Food', Amount(Decimal.parse('35'), 'CNY')),
          const Posting('Assets:Bank'),
        ],
      );

  group('LedgerController 自动保存', () {
    test('默认开启：改动后立即写入本地账本文件', () {
      final tmp = Directory.systemTemp.createTempSync('master_bean_autosave_on');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final path = '${tmp.path}/main.bean';

      final controller = LedgerController();
      controller.save(path: path);
      controller.addTransaction(lunchTxn());

      expect(controller.dirty, isFalse);
      expect(File(path).readAsStringSync(), contains('午餐'));
      final doc = LedgerDocument.parse(File(path).readAsStringSync());
      expect(checkBalance(doc.transactions.single.txn).balanced, isTrue);
    });

    test('关闭自动保存：改动只标记未保存，文件不变', () {
      final tmp = Directory.systemTemp.createTempSync('master_bean_autosave_off');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final path = '${tmp.path}/main.bean';

      final controller = LedgerController();
      controller.save(path: path);
      controller.autoSave = false;
      controller.addTransaction(lunchTxn());

      expect(controller.dirty, isTrue);
      expect(File(path).readAsStringSync(), isNot(contains('午餐')));
      // 手动保存后恢复一致
      controller.save();
      expect(controller.dirty, isFalse);
      expect(File(path).readAsStringSync(), contains('午餐'));
    });

    test('未命名账本开启自动保存时不写盘也不报错', () {
      final controller = LedgerController();
      controller.addTransaction(lunchTxn());

      expect(controller.filePath, isNull);
      expect(controller.dirty, isTrue);
      expect(controller.doc.transactions, hasLength(1));
    });

    test('写盘失败（目标不可写）只记录日志，不影响记账', () {
      final tmp = Directory.systemTemp.createTempSync('master_bean_autosave_fail');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final path = '${tmp.path}/main.bean';

      final controller = LedgerController(logger: AppLogger(enabled: false));
      // 同名目录让写盘必然失败，模拟磁盘满/权限不足等场景
      File(path).writeAsStringSync('');
      controller.save(path: path);
      File(path).deleteSync();
      Directory(path).createSync();
      controller.addTransaction(lunchTxn());

      // 交易已入账，未保存标记保留（等用户手动保存），且不向外抛错
      expect(controller.doc.transactions, hasLength(1));
      expect(controller.dirty, isTrue);
    });

    test('无本地路径时走外部写回（Android SAF）：成功后清除未保存标记',
        () async {
      final written = <String>[];
      final controller = LedgerController(
        filePath: null,
        logger: AppLogger(enabled: false),
      )..saveExternal = (text) async {
          written.add(text);
          return true;
        };
      controller.addTransaction(lunchTxn());
      // 外部写回是异步的：让事件循环跑完再断言
      await Future.delayed(Duration.zero);

      expect(written, hasLength(1));
      expect(written.single, contains('午餐'));
      expect(controller.dirty, isFalse);
    });

    test('外部写回无目标时不落盘，保持未保存标记', () async {
      final controller = LedgerController()
        ..saveExternal = (text) async => false;
      controller.addTransaction(lunchTxn());
      await Future.delayed(Duration.zero);

      expect(controller.dirty, isTrue);
      expect(controller.doc.transactions, hasLength(1));
    });

    test('外部写回失败保持未保存标记，后续改动可再次触发', () async {
      var attempts = 0;
      final controller = LedgerController(logger: AppLogger(enabled: false))
        ..saveExternal = (text) async {
          attempts++;
          throw StateError('SAF 写入被拒绝');
        };
      controller.addTransaction(lunchTxn());
      await Future.delayed(Duration.zero);

      expect(attempts, 1);
      expect(controller.dirty, isTrue);
    });
  });

  testWidgets('设置页可开关自动保存，所有设置统一写入 config.json', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('master_bean_autosave_ui');
    final oldConfigPath = AppConfig.configPathOverride;
    final oldLogDir = LogConfig.directoryOverride;
    AppConfig.configPathOverride = '${tmp.path}/config.json';
    LogConfig.directoryOverride = '${tmp.path}/logs';
    AppLogger.instance.configure(enabled: false);
    addTearDown(() {
      AppConfig.configPathOverride = oldConfigPath;
      LogConfig.directoryOverride = oldLogDir;
      AppLogger.instance.configure(enabled: false);
      tmp.deleteSync(recursive: true);
    });

    final controller = LedgerController()..newLedger();
    await tester.pumpWidget(MasterBeanApp(controller: controller));
    expect(controller.autoSave, isTrue);

    await tester.tap(find.byKey(const Key('settings')));
    await tester.pumpAndSettle();

    // 默认开启
    expect(
        tester
            .widget<Switch>(find.byKey(const Key('autosave_enabled')))
            .value,
        isTrue);

    await tester.tap(find.byKey(const Key('autosave_enabled')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('llm_settings_save')));
    await tester.pumpAndSettle();

    // 立即生效 + 统一落盘到 config.json
    expect(controller.autoSave, isFalse);
    final configFile = File('${tmp.path}/config.json');
    expect(configFile.existsSync(), isTrue);
    final root =
        jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
    expect(root['autoSave'], {'enabled': false});
    expect(root['llm'], isA<Map<String, dynamic>>());
    expect(root['logging'], isA<Map<String, dynamic>>());
    expect(root['quoteGateway'], isA<Map<String, dynamic>>());
    expect(File('${tmp.path}/save.json').existsSync(), isFalse);
    expect(File('${tmp.path}/logging.json').existsSync(), isFalse);
    expect(File('${tmp.path}/quotes.json').existsSync(), isFalse);
    expect(AutoSaveConfig.load().enabled, isFalse);
  });
}