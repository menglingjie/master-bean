import 'dart:convert';
import 'dart:io';

/// 自动保存配置，默认开启。
///
/// 配置文件：`$HOME/.master_bean/save.json`
/// （Windows 为 `%USERPROFILE%\.master_bean\save.json`），
/// 移动端由 GUI 通过 [configPathOverride] 指向应用文档目录。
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

  /// 移动端（Android/iOS）由 GUI 用 path_provider 设置覆盖路径。
  static String? configPathOverride;

  static String defaultConfigPath() {
    final override = configPathOverride;
    if (override != null) return override;
    return '${_home()}/.master_bean/save.json';
  }

  /// 读取配置；文件不存在或损坏时返回默认（开启）。
  static AutoSaveConfig load({String? path}) {
    final file = File(path ?? defaultConfigPath());
    if (!file.existsSync()) return const AutoSaveConfig();
    try {
      return AutoSaveConfig.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
      );
    } on Object {
      // 配置损坏时忽略文件，保持默认开启
      return const AutoSaveConfig();
    }
  }

  void save({String? path}) {
    final file = File(path ?? defaultConfigPath());
    file.createSync(recursive: true);
    file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(toJson())}\n',
    );
  }

  static String _home() =>
      Platform.environment['HOME'] ??
      Platform.environment['USERPROFILE'] ??
      '.';
}