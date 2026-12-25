import 'dart:convert';
import 'dart:io';

import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  group('AppConfig 统一配置文件', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('app_config_test');
    });

    tearDown(() {
      tmp.deleteSync(recursive: true);
    });

    test('各配置项保存到同一个 config.json 的不同分区且互不覆盖', () {
      final path = '${tmp.path}/config.json';
      const LlmConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-test',
        model: 'gpt-x',
      ).save(path: path);
      AutoSaveConfig(enabled: false).save(path: path);
      LogConfig(enabled: true, directory: '${tmp.path}/logs').save(path: path);
      InvestmentConfig(basis: ValuationBasis.cost).save(path: path);
      const QuoteGatewayConfig(
        enabled: true,
        endpoint: 'https://quote.example.com',
        apiKey: 'q-key',
      ).save(path: path);
      const LocaleConfig(language: LocaleConfig.english).save(path: path);

      final root =
          jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
      expect(
        root.keys,
        containsAll([
          'llm',
          'autoSave',
          'logging',
          'investment',
          'quoteGateway',
          'locale',
        ]),
      );
      expect(File('${tmp.path}/save.json').existsSync(), isFalse);
      expect(File('${tmp.path}/logging.json').existsSync(), isFalse);
      expect(File('${tmp.path}/investment.json').existsSync(), isFalse);
      expect(File('${tmp.path}/quotes.json').existsSync(), isFalse);

      expect(LlmConfig.load(path: path)!.model, 'gpt-x');
      expect(AutoSaveConfig.load(path: path).enabled, isFalse);
      expect(LogConfig.load(path: path).enabled, isTrue);
      expect(InvestmentConfig.load(path: path).basis, ValuationBasis.cost);
      expect(
        QuoteGatewayConfig.load(path: path).endpoint,
        'https://quote.example.com',
      );
      expect(LocaleConfig.load(path: path).language, LocaleConfig.english);
    });

    test('LocaleConfig 默认跟随系统并兼容非法值', () {
      final path = '${tmp.path}/config.json';
      expect(LocaleConfig.load(path: path).language, LocaleConfig.system);

      File(path).writeAsStringSync('{"locale": {"language": "ja"}}');
      expect(LocaleConfig.load(path: path).language, LocaleConfig.system);

      File(path).writeAsStringSync('{"locale": "broken"}');
      expect(LocaleConfig.load(path: path).language, LocaleConfig.system);

      const LocaleConfig(language: LocaleConfig.chinese).save(path: path);
      expect(LocaleConfig.load(path: path).language, LocaleConfig.chinese);
    });

    test('读取旧版独立文件作为兼容回退', () {
      final configPath = '${tmp.path}/config.json';
      File('${tmp.path}/save.json').writeAsStringSync('{"enabled": false}');
      File('${tmp.path}/logging.json')
          .writeAsStringSync('{"enabled": true, "directory": "/tmp/mb-logs"}');
      File('${tmp.path}/investment.json')
          .writeAsStringSync('{"basis": "cost"}');
      File('${tmp.path}/quotes.json').writeAsStringSync(
        '{"enabled": true, "endpoint": "https://quote.example.com"}',
      );

      expect(AutoSaveConfig.load(path: configPath).enabled, isFalse);
      final log = LogConfig.load(path: configPath);
      expect(log.enabled, isTrue);
      expect(log.directory, '/tmp/mb-logs');
      expect(
        InvestmentConfig.load(path: configPath).basis,
        ValuationBasis.cost,
      );
      expect(QuoteGatewayConfig.load(path: configPath).enabled, isTrue);
    });

    test('migrateLegacy 把旧文件与旧版扁平 LLM 字段合并到一个文件并清理旧文件', () {
      final configPath = '${tmp.path}/config.json';
      File(configPath).writeAsStringSync(
        jsonEncode({
          'baseUrl': 'https://api.example.com/v1',
          'apiKey': 'sk-test',
          'model': 'gpt-x',
          'maskAmounts': false,
        }),
      );
      File('${tmp.path}/save.json').writeAsStringSync('{"enabled": false}');
      File('${tmp.path}/logging.json')
          .writeAsStringSync('{"enabled": true, "directory": "/tmp/mb-logs"}');
      File('${tmp.path}/investment.json')
          .writeAsStringSync('{"basis": "cost"}');
      File('${tmp.path}/quotes.json').writeAsStringSync(
        '{"enabled": true, "endpoint": "https://quote.example.com"}',
      );

      expect(AppConfig.migrateLegacy(path: configPath), isTrue);

      final root = jsonDecode(
        File(configPath).readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(root['llm'], isA<Map<String, dynamic>>());
      expect(root.containsKey('baseUrl'), isFalse);
      expect(root['autoSave'], {'enabled': false});
      expect(root['logging'], {'enabled': true, 'directory': '/tmp/mb-logs'});
      expect(root['investment'], {'basis': 'cost'});
      expect(root['quoteGateway'], {
        'enabled': true,
        'endpoint': 'https://quote.example.com',
      });
      expect(File('${tmp.path}/save.json').existsSync(), isFalse);
      expect(File('${tmp.path}/logging.json').existsSync(), isFalse);
      expect(File('${tmp.path}/investment.json').existsSync(), isFalse);
      expect(File('${tmp.path}/quotes.json').existsSync(), isFalse);

      expect(LlmConfig.load(path: configPath)!.maskAmounts, isFalse);
      expect(AutoSaveConfig.load(path: configPath).enabled, isFalse);
      expect(LogConfig.load(path: configPath).enabled, isTrue);
      expect(
        InvestmentConfig.load(path: configPath).basis,
        ValuationBasis.cost,
      );
      expect(QuoteGatewayConfig.load(path: configPath).isConfigured, isTrue);
      // 再次迁移无变化。
      expect(AppConfig.migrateLegacy(path: configPath), isFalse);
    });

    test('统一文件缺省分区时保持默认值', () {
      final path = '${tmp.path}/config.json';
      File(path).writeAsStringSync('{ not json');
      expect(AutoSaveConfig.load(path: path).enabled, isTrue);
      expect(LogConfig.load(path: path).enabled, isFalse);
      expect(InvestmentConfig.load(path: path).basis, ValuationBasis.market);
      expect(QuoteGatewayConfig.load(path: path).isConfigured, isFalse);
      expect(LlmConfig.load(path: path), isNull);
    });
  });
}
