import 'dart:convert';
import 'dart:io';

import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  group('AutoSaveConfig', () {
    test('默认开启', () {
      final tmp = Directory.systemTemp.createTempSync('save_cfg_default');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final config = AutoSaveConfig.load(path: '${tmp.path}/missing.json');
      expect(config.enabled, isTrue);
    });

    test('save/load 往返', () {
      final tmp = Directory.systemTemp.createTempSync('save_cfg_test');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final path = '${tmp.path}/save.json';
      AutoSaveConfig(enabled: false).save(path: path);
      expect(AutoSaveConfig.load(path: path).enabled, isFalse);

      AutoSaveConfig(enabled: true).save(path: path);
      expect(AutoSaveConfig.load(path: path).enabled, isTrue);
    });

    test('JSON 缺省 enabled 视为开启', () {
      final config = AutoSaveConfig.fromJson(const {});
      expect(config.enabled, isTrue);
    });

    test('配置文件损坏时保持默认开启', () {
      final tmp = Directory.systemTemp.createTempSync('save_cfg_broken');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final path = '${tmp.path}/save.json';
      File(path).writeAsStringSync('{ not json');
      expect(AutoSaveConfig.load(path: path).enabled, isTrue);
    });

    test('保存到统一配置文件的 autoSave 分区（带缩进 JSON）', () {
      final tmp = Directory.systemTemp.createTempSync('save_cfg_json');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final path = '${tmp.path}/config.json';
      AutoSaveConfig(enabled: false).save(path: path);
      final text = File(path).readAsStringSync();
      expect(
        text.trim(),
        const JsonEncoder.withIndent('  ').convert({
          'autoSave': {'enabled': false},
        }),
      );
    });

    test('configPathOverride 覆盖默认路径', () {
      final tmp = Directory.systemTemp.createTempSync('save_cfg_override');
      addTearDown(() {
        AutoSaveConfig.configPathOverride = null;
        tmp.deleteSync(recursive: true);
      });
      AutoSaveConfig.configPathOverride = '${tmp.path}/save.json';
      expect(AutoSaveConfig.defaultConfigPath(), '${tmp.path}/save.json');
      AutoSaveConfig().save();
      expect(File('${tmp.path}/save.json').existsSync(), isTrue);
    });
  });
}
