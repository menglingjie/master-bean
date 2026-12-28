import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/ios_ledger_file.dart';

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

  test('open 解码书签、显示名与 UTF-8 内容', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'open');
      return {
        'bookmark': 'Ym9va21hcms=',
        'name': 'me.bean',
        'bytes': Uint8List.fromList(
          utf8.encode('2026-01-01 open Assets:Cash CNY\n'),
        ),
      };
    });

    final opened = await const IosLedgerFileChannel().open();

    expect(opened, isNotNull);
    expect(opened!.bookmark, 'Ym9va21hcms=');
    expect(opened.name, 'me.bean');
    expect(opened.text, '2026-01-01 open Assets:Cash CNY\n');
  });

  test('open 取消时返回 null', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);

    expect(await const IosLedgerFileChannel().open(), isNull);
  });

  test('read 用已保存的书签恢复账本内容', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'read');
      expect(call.arguments['bookmark'], 'b2xk');
      return {
        'bookmark': 'bmV3',
        'name': 'me.bean',
        'bytes': Uint8List.fromList(utf8.encode('restored')),
      };
    });

    final file = await const IosLedgerFileChannel().read('b2xk');

    expect(file.text, 'restored');
    expect(file.name, 'me.bean');
    expect(file.bookmark, 'bmV3');
  });

  test('saveAs 返回新书签，不要求内容回传', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'saveAs');
      expect(call.arguments['fileName'], 'main.bean');
      expect(call.arguments['bytes'], isA<Uint8List>());
      return {'bookmark': 'bmV3', 'name': 'new.bean'};
    });

    final saved = await const IosLedgerFileChannel().saveAs(
      fileName: 'main.bean',
      text: 'text',
    );

    expect(saved, isNotNull);
    expect(saved!.bookmark, 'bmV3');
    expect(saved.name, 'new.bean');
  });

  test('write 把书签与内容传给原生通道', () async {
    MethodCall? seen;
    messenger.setMockMethodCallHandler(channel, (call) async {
      seen = call;
      return null;
    });

    await const IosLedgerFileChannel().write('Ym9vaw==', 'hello');

    expect(seen, isNotNull);
    expect(seen!.method, 'write');
    expect(seen!.arguments['bookmark'], 'Ym9vaw==');
    expect(utf8.decode(seen!.arguments['bytes'] as Uint8List), 'hello');
  });

  test('位置信息不完整时抛出 StateError', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return {'bookmark': '', 'name': 'me.bean'};
    });

    await expectLater(
      const IosLedgerFileChannel().open(),
      throwsA(isA<StateError>()),
    );
  });
}
