import 'app_config.dart';

/// 界面语言偏好设置。
///
/// 配置保存在统一配置文件 `~/.master_bean/config.json` 的 `locale` 分区：
/// - `system`：跟随系统语言（默认）
/// - `zh`：简体中文
/// - `en`：English
class LocaleConfig {
  static const String system = 'system';
  static const String chinese = 'zh';
  static const String english = 'en';

  /// 支持的语言偏好值。
  static const supported = [system, chinese, english];

  /// 语言偏好；非法值回退 `system`。
  final String language;

  const LocaleConfig({this.language = system});

  factory LocaleConfig.fromJson(Map<String, dynamic> json) {
    final raw = json['language'];
    final value = raw is String ? raw.trim() : '';
    return LocaleConfig(
      language: supported.contains(value) ? value : system,
    );
  }

  Map<String, dynamic> toJson() => {'language': language};

  /// 统一配置文件路径覆盖（等价于 [AppConfig.configPathOverride]）。
  static String? get configPathOverride => AppConfig.configPathOverride;

  static set configPathOverride(String? value) =>
      AppConfig.configPathOverride = value;

  static String defaultConfigPath() => AppConfig.defaultConfigPath();

  static LocaleConfig load({String? path}) {
    final filePath = path ?? defaultConfigPath();
    final root = AppConfig.readFile(path: filePath);
    final section = root['locale'];
    if (section is Map) {
      try {
        return LocaleConfig.fromJson(Map<String, dynamic>.from(section));
      } on Object {
        return const LocaleConfig();
      }
    }
    return const LocaleConfig();
  }

  void save({String? path}) {
    AppConfig.updateFile((root) {
      root['locale'] = toJson();
    }, path: path ?? defaultConfigPath());
  }
}
