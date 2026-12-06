import 'package:flutter_test/flutter_test.dart';
import 'package:master_bean/ledger_controller.dart';

void main() {
  group('LedgerController SAF 状态', () {
    final uri = Uri.parse(
      'content://com.android.externalstorage.documents/document/primary%3Ame.bean',
    );

    test('从 content URI 打开时记录目标与显示名', () {
      final controller = LedgerController();
      controller.openText(
        '2026-01-01 open Assets:Cash CNY\n',
        null,
        uri: uri,
        name: 'me.bean',
      );

      expect(controller.filePath, isNull);
      expect(controller.contentUri, uri);
      expect(controller.displayName, 'me.bean');
      expect(controller.dirty, isFalse);
    });

    test('打开本地文件会清空上一次的 SAF 目标', () {
      final controller = LedgerController();
      controller.openText('', null, uri: uri, name: 'me.bean');
      controller.openText('', '/tmp/main.bean');

      expect(controller.filePath, '/tmp/main.bean');
      expect(controller.contentUri, isNull);
      expect(controller.displayName, isNull);
    });

    test('新建账本会清空 SAF 目标，避免写回旧文件', () {
      final controller = LedgerController();
      controller.openText('', null, uri: uri, name: 'me.bean');
      controller.newLedger(withDefaultAccounts: false);

      expect(controller.filePath, isNull);
      expect(controller.contentUri, isNull);
      expect(controller.displayName, isNull);
      expect(controller.dirty, isFalse);
    });

    test('markSaved 可同步 SAF 目标并清除未保存标记', () {
      final controller = LedgerController();
      controller.openText('', null, uri: uri, name: 'me.bean');
      controller.addAccount(date: '2026-01-01', account: 'Assets:Cash');
      expect(controller.dirty, isTrue);

      final savedUri = Uri.parse(
        'content://com.android.externalstorage.documents/document/primary%3Anew.bean',
      );
      controller.markSaved(null, uri: savedUri, name: 'new.bean');

      expect(controller.contentUri, savedUri);
      expect(controller.displayName, 'new.bean');
      expect(controller.dirty, isFalse);
    });
  });
}
