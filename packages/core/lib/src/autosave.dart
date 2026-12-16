import 'app_config.dart';

/// 自动保存配置，默认开启。
///
/// 配置保存在统一配置文件 `$HOME/.master_bean/config.json` 的 `autoSave`
/// 分区（Windows 为 `%USERPROFILE%\.master_bean\config.json`），
/// 移动端由 GUI 通过 [AppConfig.configPathOverride] 指向应用文档目录。
/// 同时兼容读取旧版独立文件 `save.json`。
///
/// 自动保存只在账本已有本地保存路径时生效：新建未命名账本，或移动端
/// SAF（URI 无本地路径）打开的账本仍需手动保存/另存为。
class AutoSaveConfig {
  /// 是否在每次改动后立即写盘。
  final bool enabled;

  const AutoSaveConfig({this.enabled = true});

  factory AutoSaveConfig.fromJson(Map<String, dynamic> json) =>
      AutoSaveConfig(enabled: json['enabled'] != false);

  Map<String, dynamic> toJson() => {'enabled': enabled};

  /// 统一配置文件路径覆盖（兼容旧调用方；等价于 [AppConfig.configPathOverride]）。
  static String? get configPathOverride => AppConfig.configPathOverride;

  static set configPathOverride(String? value) =>
      AppConfig.configPathOverride = value;

  static String defaultConfigPath() => AppConfig.defaultConfigPath();

  /// 读取配置；文件不存在或损坏时返回默认（开启）。
  static AutoSaveConfig load({String? path}) {
    final filePath = path ?? defaultConfigPath();
    final root = AppConfig.readFile(path: filePath);
    final section = root['autoSave'];
    if (section is Map) {
      try {
        return AutoSaveConfig.fromJson(Map<String, dynamic>.from(section));
      } on Object {
        return const AutoSaveConfig();
      }
    }
    if (section is bool) return AutoSaveConfig(enabled: section);

    // 兼容直接读取旧版 save.json（顶层 enabled）。
    if (root['enabled'] is bool) {
      return AutoSaveConfig(enabled: root['enabled'] != false);
    }

    final legacy = AppConfig.readLegacyFile(filePath, 'save.json');
    if (legacy != null) {
      try {
        return AutoSaveConfig.fromJson(legacy);
      } on Object {
        return const AutoSaveConfig();
      }
    }
    return const AutoSaveConfig();
  }

  void save({String? path}) {
    AppConfig.updateFile((root) {
      root.remove('enabled');
      root['autoSave'] = toJson();
    }, path: path ?? defaultConfigPath());
  }
}
