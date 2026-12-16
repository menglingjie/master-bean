import 'dart:convert';
import 'dart:io';

import 'app_config.dart';

/// 日志配置，默认关闭。
///
/// 配置保存在统一配置文件 `$HOME/.master_bean/config.json` 的 `logging` 分区
/// （Windows 为 `%USERPROFILE%\.master_bean\config.json`），
/// 移动端由 GUI 通过 [AppConfig.configPathOverride] 指向应用文档目录。
/// 同时兼容读取旧版独立文件 `logging.json`。
///
/// 也支持环境变量覆盖：
/// - `MBEAN_LOG=1|true|yes` 打开日志，`0|false|no` 关闭
/// - `MBEAN_LOG_DIR=/path` 指定日志目录
class LogConfig {
  /// 是否写入日志文件。
  final bool enabled;

  /// 日志目录；null 表示默认目录（见 [defaultDirectory]）。
  final String? directory;

  const LogConfig({this.enabled = false, this.directory});

  factory LogConfig.fromJson(Map<String, dynamic> json) {
    final dir = (json['directory'] as String? ?? '').trim();
    return LogConfig(
      enabled: json['enabled'] == true,
      directory: dir.isEmpty ? null : dir,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    if (directory != null) 'directory': directory,
  };

  /// 统一配置文件路径覆盖（兼容旧调用方；等价于 [AppConfig.configPathOverride]）。
  static String? get configPathOverride => AppConfig.configPathOverride;

  static set configPathOverride(String? value) =>
      AppConfig.configPathOverride = value;

  /// 移动端没有可靠的 HOME 时，由 GUI 指定日志目录。
  static String? directoryOverride;

  static String defaultConfigPath() => AppConfig.defaultConfigPath();

  /// 默认日志目录：`$HOME/.master_bean/logs`。
  static String defaultDirectory() {
    final override = directoryOverride;
    if (override != null) return override;
    return '${_home()}/.master_bean/logs';
  }

  /// 读取配置并用环境变量覆盖。文件不存在或损坏时返回默认（关闭）。
  static LogConfig load({String? path}) {
    var config = const LogConfig();
    final filePath = path ?? defaultConfigPath();
    final root = AppConfig.readFile(path: filePath);
    final section = root['logging'];
    if (section is Map) {
      try {
        config = LogConfig.fromJson(Map<String, dynamic>.from(section));
      } on Object {
        // 配置损坏时忽略，保持默认关闭
      }
    } else if (root.containsKey('enabled') || root.containsKey('directory')) {
      // 兼容直接读取旧版 logging.json（顶层 enabled/directory）。
      try {
        config = LogConfig.fromJson(root);
      } on Object {
        config = const LogConfig();
      }
    } else {
      final legacy = AppConfig.readLegacyFile(filePath, 'logging.json');
      if (legacy != null) {
        try {
          config = LogConfig.fromJson(legacy);
        } on Object {
          config = const LogConfig();
        }
      }
    }

    final env = Platform.environment;
    final envEnabled = _parseBool(env['MBEAN_LOG']);
    final envDir = env['MBEAN_LOG_DIR']?.trim();
    return LogConfig(
      enabled: envEnabled ?? config.enabled,
      directory: envDir == null || envDir.isEmpty ? config.directory : envDir,
    );
  }

  void save({String? path}) {
    AppConfig.updateFile((root) {
      root.remove('enabled');
      root.remove('directory');
      root['logging'] = toJson();
    }, path: path ?? defaultConfigPath());
  }

  static String _home() =>
      Platform.environment['HOME'] ??
      Platform.environment['USERPROFILE'] ??
      '.';

  static bool? _parseBool(String? value) {
    if (value == null) return null;
    switch (value.trim().toLowerCase()) {
      case '1':
      case 'true':
      case 'yes':
      case 'on':
        return true;
      case '0':
      case 'false':
      case 'no':
      case 'off':
        return false;
      default:
        return null;
    }
  }
}

/// 轻量文件日志：启用时按天写入 `mbean-YYYY-MM-DD.log`，每行一个 JSON。
///
/// 默认关闭；未启用时所有写入都是空操作。日志失败会被静默忽略，
/// 绝不影响记账等主流程。
class AppLogger {
  /// 全局默认实例。未显式 [configure] 时，首次写入会自动读取
  /// [LogConfig]（默认关闭）。
  static final AppLogger instance = AppLogger._unconfigured();

  bool _enabled;
  bool _configured;
  String? _directory;

  /// 显式配置的实例（测试或需要独立日志目录时使用）。
  AppLogger({bool enabled = false, String? directory})
    : this._(enabled, directory);

  AppLogger._(this._enabled, this._directory) : _configured = true;

  AppLogger._unconfigured()
    : _enabled = false,
      _configured = false,
      _directory = null;

  bool get enabled {
    _ensureConfigured();
    return _enabled;
  }

  /// 当前日志目录（即使未启用也可用于界面展示）。
  String get directory {
    _ensureConfigured();
    return _directory ?? LogConfig.defaultDirectory();
  }

  void configure({required bool enabled, String? directory}) {
    _enabled = enabled;
    _directory = directory;
    _configured = true;
  }

  /// 从 [LogConfig] 重新加载开关与目录。
  void configureFromConfig({String? path}) {
    final config = LogConfig.load(path: path);
    configure(enabled: config.enabled, directory: config.directory);
  }

  void info(String category, [Object? data]) => _write('info', category, data);

  void warn(String category, [Object? data]) => _write('warn', category, data);

  void error(
    String category,
    Object error, {
    Object? data,
    StackTrace? stackTrace,
  }) => _write('error', category, data, error: error, stackTrace: stackTrace);

  void _ensureConfigured() {
    if (_configured) return;
    _configured = true;
    try {
      final config = LogConfig.load();
      _enabled = config.enabled;
      _directory = config.directory;
    } on Object {
      _enabled = false;
    }
  }

  void _write(
    String level,
    String category,
    Object? data, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (!enabled) return;
    try {
      final now = DateTime.now();
      final record = <String, Object?>{
        'time': now.toIso8601String(),
        'level': level,
        'category': category,
        'data': ?data,
        if (error != null) 'error': error.toString(),
        if (stackTrace != null) 'stackTrace': stackTrace.toString(),
      };
      final dir = Directory(directory);
      dir.createSync(recursive: true);
      final file = File('${dir.path}/mbean-${_date(now)}.log');
      file.writeAsStringSync(
        '${jsonEncode(record)}\n',
        mode: FileMode.append,
        flush: true,
      );
    } on Object {
      // 日志写入失败不能影响主流程
    }
  }

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
