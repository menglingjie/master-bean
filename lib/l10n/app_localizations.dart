import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'app_en_strings.dart';

/// 界面本地化：中文原文作为 key，英文查表返回译文。
///
/// 中文界面直接返回原文；缺失英文译文时回退中文，方便增量补齐且不会崩溃。
/// 支持 `{name}` 占位符与简单英文单复数（见 [plural]）。
class AppLocalizations {
  final Locale locale;

  const AppLocalizations(this.locale);

  static const supportedLocales = [Locale('zh'), Locale('en')];

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// 读取当前本地化；未注册 delegate 时回退中文（独立组件测试与局部预览）。
  static AppLocalizations of(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations) ??
      const AppLocalizations(Locale('zh'));

  bool get isEnglish => locale.languageCode == 'en';

  /// 翻译固定文案。
  String tr(String zh) => isEnglish ? (enStrings[zh] ?? zh) : zh;

  /// 翻译带 `{name}` 占位符的模板。
  String tf(String zh, Map<String, Object?> args) {
    final template = tr(zh);
    return _format(template, args);
  }

  /// 翻译带数量的模板；中文使用原文，英文可按单复数选择形式。
  ///
  /// [n] 会自动作为 `{n}` 占位符注入；其余占位符通过 [args] 传入。
  String plural(String zh, num n, {Map<String, Object?>? args}) {
    final effective = <String, Object?>{...?args, 'n': n};
    if (!isEnglish) return _format(zh, effective);
    final forms = enPlurals[zh];
    final template = forms == null
        ? (enStrings[zh] ?? zh)
        : (n == 1 ? forms.$1 : forms.$2);
    return _format(template, effective);
  }

  static String _format(String template, Map<String, Object?> args) {
    var result = template;
    for (final entry in args.entries) {
      result = result.replaceAll('{${entry.key}}', '${entry.value}');
    }
    return result;
  }
}

extension AppLocalizationsX on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);

  /// 当前有效界面语言代码（`zh` / `en`），用于生成新写入账本的默认别名/摘要。
  String get dataLanguageCode => l10n.locale.languageCode;

  /// 翻译固定文案，例如 `context.tr('保存')`。
  String tr(String zh) => l10n.tr(zh);

  /// 翻译带占位符的模板，例如 `context.tf('已更新 {n} 项', {'n': 3})`。
  String tf(String zh, Map<String, Object?> args) => l10n.tf(zh, args);

  /// 翻译带数量的模板，例如 `context.plural('共 {n} 笔', count)`。
  String plural(String zh, num n, {Map<String, Object?>? args}) =>
      l10n.plural(zh, n, args: args);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'zh' || locale.languageCode == 'en';

  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture(AppLocalizations(locale));

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
