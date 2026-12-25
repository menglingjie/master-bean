import 'dart:convert';
import 'dart:io';

/// 统一软件配置文件（`~/.master_bean/config.json`）。
///
/// 所有可持久化设置都放在同一个 JSON 文件中，按顶层分区存放：
/// - `llm`：一句话记账（OpenAI 兼容 API）
/// - `llmSession`：按功能区分的 LLM 持久会话 ID（OpenCode 路由亲和与提示词缓存）
/// - `autoSave`：自动保存开关
/// - `logging`：诊断日志
/// - `investment`：投资估值口径
/// - `quoteGateway`：行情网关
/// - `locale`：界面语言偏好
///
/// 各配置类仍可独立 `load()`/`save()`，但读写时只更新自己对应的分区，
/// 保留其他分区与未知字段，避免互相覆盖。旧版独立文件
/// （`save.json`/`logging.json`/`investment.json`/`quotes.json` 以及
/// 顶层的 LLM 字段）在读取时兼容，并可由 [migrateLegacy] 合并进统一文件。
class AppConfig {
  AppConfig._();

  /// 统一配置文件路径覆盖（移动端由 GUI 指向应用文档目录，测试亦可使用）。
  static String? configPathOverride;

  static String defaultConfigPath() {
    final override = configPathOverride;
    if (override != null) return override;
    final home =
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    return '$home/.master_bean/config.json';
  }

  /// 读取配置文件为 JSON Map；文件不存在或损坏时返回空 Map。
  static Map<String, dynamic> readFile({String? path}) {
    return readRawFile(path ?? defaultConfigPath()) ?? <String, dynamic>{};
  }

  /// 读取任意 JSON 文件；不存在、损坏或不是对象时返回 null。
  static Map<String, dynamic>? readRawFile(String path) {
    final file = File(path);
    if (!file.existsSync()) return null;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            entry.key.toString(): entry.value,
        };
      }
    } on Object {
      // 配置损坏时忽略，调用方使用默认值。
    }
    return null;
  }

  /// 以带缩进的 JSON 写入文件（自动创建父目录）。
  static void writeFile(Map<String, dynamic> data, {String? path}) {
    final file = File(path ?? defaultConfigPath());
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(data)}\n',
    );
  }

  /// 读取-修改-写回统一配置文件，保留其他配置分区。
  static void updateFile(
    void Function(Map<String, dynamic> root) update, {
    String? path,
  }) {
    final filePath = path ?? defaultConfigPath();
    final root = readFile(path: filePath);
    update(root);
    writeFile(root, path: filePath);
  }

  /// 读取旧版独立配置文件（与 [configPath] 同目录）；不存在或损坏返回 null。
  static Map<String, dynamic>? readLegacyFile(
    String configPath,
    String fileName,
  ) {
    final legacyPath = _legacyPath(configPath, fileName);
    if (_samePath(legacyPath, configPath)) return null;
    return readRawFile(legacyPath);
  }

  /// 把旧版独立配置文件与旧版顶层 LLM 字段迁移进统一配置文件。
  ///
  /// 迁移成功写入后删除已合并的旧文件；返回是否发生了迁移。
  static bool migrateLegacy({String? path}) {
    final configPath = path ?? defaultConfigPath();
    final root = readFile(path: configPath);
    var changed = false;
    final filesToDelete = <String>[];

    // 旧版 config.json 把 LLM 字段直接放在顶层，迁移到 llm 分区。
    if (root['llm'] is! Map && root.keys.any(_llmKeys.contains)) {
      root['llm'] = {
        for (final key in _llmKeys)
          if (root.containsKey(key)) key: root[key],
      };
      for (final key in _llmKeys) {
        root.remove(key);
      }
      changed = true;
    }

    void migrateFile(String section, String fileName, Set<String> keys) {
      if (root[section] is Map) return;
      final legacyPath = _legacyPath(configPath, fileName);
      if (_samePath(legacyPath, configPath)) return;
      final legacy = readRawFile(legacyPath);
      if (legacy == null || !legacy.keys.any(keys.contains)) return;
      root[section] = legacy;
      filesToDelete.add(legacyPath);
      changed = true;
    }

    migrateFile('logging', 'logging.json', const {'enabled', 'directory'});
    migrateFile('autoSave', 'save.json', const {'enabled'});
    migrateFile('investment', 'investment.json', const {'basis'});
    migrateFile('quoteGateway', 'quotes.json', const {
      'enabled',
      'endpoint',
      'apiKey',
      'timeoutMs',
    });

    if (!changed) return false;
    writeFile(root, path: configPath);
    for (final legacyPath in filesToDelete) {
      try {
        File(legacyPath).deleteSync();
      } on Object {
        // 旧文件删除失败不影响新配置生效。
      }
    }
    return true;
  }

  static const _llmKeys = {
    'baseUrl',
    'apiKey',
    'model',
    'defaultPaymentAccount',
    'maskAmounts',
  };

  static String _legacyPath(String configPath, String fileName) {
    final dir = File(configPath).parent.path;
    return '$dir${Platform.pathSeparator}$fileName';
  }

  static bool _samePath(String a, String b) {
    return File(a).absolute.path == File(b).absolute.path;
  }
}
