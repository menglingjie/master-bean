import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

/// 把 [LocaleController] 提供给任意深层页面（如从一句话记账打开的设置页），
/// 使语言切换在所有入口都能即时生效。
class LocaleScope extends InheritedNotifier<LocaleController> {
  final LocaleController controller;

  const LocaleScope({super.key, required this.controller, required super.child})
    : super(notifier: controller);

  static LocaleController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LocaleScope>()?.controller;

  static LocaleController? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<LocaleScope>()?.controller;
}

/// 界面语言状态：读取/保存 [LocaleConfig]，并通知根 [MaterialApp] 重建。
///
/// [language] 取值 `system` / `zh` / `en`；[locale] 为 null 表示跟随系统。
class LocaleController extends ChangeNotifier {
  LocaleController({String? initialLanguage})
    : _language = _normalize(initialLanguage ?? LocaleConfig.load().language),
      _fixed = false;

  /// 测试/预览用固定语言：不读写配置文件。
  LocaleController.fixed(Locale locale)
    : _language = _normalize(locale.languageCode),
      _fixed = true;

  String _language;
  final bool _fixed;

  String get language => _language;

  Locale? get locale => switch (_language) {
    LocaleConfig.chinese => const Locale('zh'),
    LocaleConfig.english => const Locale('en'),
    _ => null,
  };

  /// 切换语言并持久化（固定模式只改内存状态）。
  void setLanguage(String language) {
    final normalized = _normalize(language);
    if (!_fixed) LocaleConfig(language: normalized).save();
    if (normalized == _language) return;
    _language = normalized;
    notifyListeners();
  }

  static String _normalize(String value) =>
      LocaleConfig.supported.contains(value) ? value : LocaleConfig.system;
}
