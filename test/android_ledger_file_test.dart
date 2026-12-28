import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/android_ledger_file.dart';
import 'package:master_bean_core/master_bean_core.dart';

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

  test('open 解码 URI、显示名与 UTF-8 内容', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'open');
      return {
        'uri': 'content://docs/primary%3Ame.bean',
        'name': 'me.bean',
        'bytes': Uint8List.fromList(
          utf8.encode('2026-01-01 open Assets:Cash CNY\n'),
        ),
      };
    });

    final opened = await const AndroidLedgerFileChannel().open();

    expect(opened, isNotNull);
    expect(opened!.uri.toString(), 'content://docs/primary%3Ame.bean');
    expect(opened.name, 'me.bean');
    expect(opened.text, '2026-01-01 open Assets:Cash CNY\n');
  });

  test('open 取消时返回 null', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);

    expect(await const AndroidLedgerFileChannel().open(), isNull);
  });

  test('read 用已保存的 URI 恢复账本内容', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'read');
      expect(call.arguments['uri'], 'content://docs/primary%3Ame.bean');
      return {
        'uri': 'content://docs/primary%3Ame.bean',
        'name': 'me.bean',
        'bytes': Uint8List.fromList(utf8.encode('restored')),
      };
    });

    final file = await const AndroidLedgerFileChannel().read(
      Uri.parse('content://docs/primary%3Ame.bean'),
    );

    expect(file.text, 'restored');
    expect(file.name, 'me.bean');
  });

  test('read 缺少内容时抛结构化 StateError', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return {'uri': 'content://docs/primary%3Ame.bean', 'name': 'me.bean'};
    });

    await expectLater(
      const AndroidLedgerFileChannel().read(
        Uri.parse('content://docs/primary%3Ame.bean'),
      ),
      throwsA(
        allOf(
          isA<StateError>(),
          isA<CoreStructuredError>().having(
            (e) => e.coreError.code,
            'code',
            CoreErrorCode.androidFileNoContent,
          ),
        ),
      ),
    );
  });

  test('saveAs 返回新位置，不要求内容回传', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'saveAs');
      expect(call.arguments['fileName'], 'main.bean');
      expect(call.arguments['bytes'], isA<Uint8List>());
      return {'uri': 'content://docs/primary%3Anew.bean', 'name': 'new.bean'};
    });

    final saved = await const AndroidLedgerFileChannel().saveAs(
      fileName: 'main.bean',
      text: 'text',
    );

    expect(saved, isNotNull);
    expect(saved!.uri.toString(), 'content://docs/primary%3Anew.bean');
    expect(saved.name, 'new.bean');
  });

  test('write 把 URI 与内容传给原生通道', () async {
    MethodCall? seen;
    messenger.setMockMethodCallHandler(channel, (call) async {
      seen = call;
      return null;
    });

    await const AndroidLedgerFileChannel().write(
      Uri.parse('content://docs/primary%3Ame.bean'),
      'hello',
    );

    expect(seen, isNotNull);
    expect(seen!.method, 'write');
    expect(seen!.arguments['uri'], 'content://docs/primary%3Ame.bean');
    expect(utf8.decode(seen!.arguments['bytes'] as Uint8List), 'hello');
  });

  test('open 返回不完整位置时抛结构化 androidFileIncompleteLocation', () async {
    for (final map in [
      {'name': 'me.bean', 'bytes': Uint8List(0)},
      {'uri': 'content://x', 'bytes': Uint8List(0)},
      {'uri': 123, 'name': 'me.bean', 'bytes': Uint8List(0)},
      {'uri': 'content://x', 'name': 123, 'bytes': Uint8List(0)},
    ]) {
      messenger.setMockMethodCallHandler(channel, (call) async => map);
      await expectLater(
        const AndroidLedgerFileChannel().open(),
        throwsA(
          allOf(
            isA<StateError>(),
            isA<CoreStructuredError>().having(
              (e) => e.coreError.code,
              'code',
              CoreErrorCode.androidFileIncompleteLocation,
            ),
          ),
        ),
        reason: '$map',
      );
    }
  });

  test('open 返回非法 bytes 类型时抛结构化 androidFileNoContent', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return {
        'uri': 'content://docs/primary%3Ame.bean',
        'name': 'me.bean',
        'bytes': 'not-bytes',
      };
    });
    await expectLater(
      const AndroidLedgerFileChannel().open(),
      throwsA(
        allOf(
          isA<StateError>(),
          isA<CoreStructuredError>().having(
            (e) => e.coreError.code,
            'code',
            CoreErrorCode.androidFileNoContent,
          ),
        ),
      ),
    );
  });

  test('read 返回 null 时抛结构化 androidFileNoContent', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    await expectLater(
      const AndroidLedgerFileChannel().read(
        Uri.parse('content://docs/primary%3Ame.bean'),
      ),
      throwsA(
        allOf(
          isA<StateError>(),
          isA<CoreStructuredError>().having(
            (e) => e.coreError.code,
            'code',
            CoreErrorCode.androidFileNoContent,
          ),
        ),
      ),
    );
  });

  test('saveAs 取消时返回 null 且不上报写入成功', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'saveAs');
      return null;
    });
    expect(
      await const AndroidLedgerFileChannel().saveAs(
        fileName: 'main.bean',
        text: 'text',
      ),
      isNull,
    );
  });
}
