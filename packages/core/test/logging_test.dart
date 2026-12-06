import 'dart:convert';
import 'dart:io';

import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  group('LogConfig', () {
    test('默认关闭', () {
      final tmp = Directory.systemTemp.createTempSync('log_cfg_empty');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final config = LogConfig.load(path: '${tmp.path}/missing.json');
      expect(config.enabled, isFalse);
      expect(config.directory, isNull);
    });

    test('save/load 往返', () {
      final tmp = Directory.systemTemp.createTempSync('log_cfg_test');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final path = '${tmp.path}/logging.json';
      LogConfig(enabled: true, directory: tmp.path).save(path: path);
      final loaded = LogConfig.load(path: path);
      expect(loaded.enabled, isTrue);
      expect(loaded.directory, tmp.path);
    });
  });

  group('AppLogger', () {
    test('未启用时不写文件', () {
      final tmp = Directory.systemTemp.createTempSync('log_off');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final logger = AppLogger(enabled: false, directory: tmp.path);
      logger.info('test.event', {'value': 1});
      expect(tmp.listSync(), isEmpty);
    });

    test('启用时按行写入 JSON', () {
      final tmp = Directory.systemTemp.createTempSync('log_on');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final logger = AppLogger(enabled: true, directory: tmp.path);
      logger.info('test.event', {'value': 1, 'text': '中文'});
      logger.error('test.error', StateError('boom'));

      final files = tmp.listSync().whereType<File>().toList();
      expect(files, hasLength(1));
      final lines = files.single
          .readAsLinesSync()
          .where((line) => line.isNotEmpty)
          .toList();
      expect(lines, hasLength(2));
      final first = jsonDecode(lines[0]) as Map<String, dynamic>;
      expect(first['level'], 'info');
      expect(first['category'], 'test.event');
      expect(first['data'], {'value': 1, 'text': '中文'});
      final second = jsonDecode(lines[1]) as Map<String, dynamic>;
      expect(second['level'], 'error');
      expect(second['error'], contains('boom'));
    });
  });
}
