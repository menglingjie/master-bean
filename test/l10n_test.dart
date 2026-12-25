import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:master_bean/l10n/app_localizations.dart';
import 'package:master_bean/locale_controller.dart';
import 'package:master_bean_core/master_bean_core.dart';

void main() {
  test('AppLocalizations 中文返回原文，英文查表并支持占位符与单复数', () {
    const zh = AppLocalizations(Locale('zh'));
    const en = AppLocalizations(Locale('en'));

    expect(zh.tr('保存'), '保存');
    expect(en.tr('保存'), 'Save');
    expect(en.tr('不存在的文案'), '不存在的文案');

    expect(zh.tf('共 {n} 笔', {'n': 3}), '共 3 笔');
    expect(en.tf('共 {n} 笔', {'n': 3}), '共 3 笔');
  });

  testWidgets('MaterialApp 注册 delegate 后英文文案生效', (tester) async {
    var text = '';
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            text = context.tr('保存');
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(text, 'Save');
  });

  testWidgets('无本地化 delegate 时组件回退中文', (tester) async {
    var text = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            text = context.tr('保存');
            return const SizedBox();
          },
        ),
      ),
    );
    expect(text, '保存');
  });

  test('LocaleController 固定模式切换语言并通知监听者', () {
    final controller = LocaleController.fixed(const Locale('zh'));
    var notified = 0;
    controller.addListener(() => notified++);
    expect(controller.locale, const Locale('zh'));
    controller.setLanguage(LocaleConfig.english);
    expect(controller.locale, const Locale('en'));
    expect(notified, 1);
    controller.setLanguage(LocaleConfig.english);
    expect(notified, 1);
  });

  test('LocaleController 默认读取统一配置并保存切换', () {
    final tmp = Directory.systemTemp.createTempSync('locale_controller_test');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final path = '${tmp.path}/config.json';
    LocaleConfig.configPathOverride = path;
    addTearDown(() => LocaleConfig.configPathOverride = null);

    final controller = LocaleController();
    expect(controller.locale, isNull);
    controller.setLanguage(LocaleConfig.english);
    expect(controller.locale, const Locale('en'));
    expect(LocaleConfig.load(path: path).language, LocaleConfig.english);
  });
}
