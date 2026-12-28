import 'dart:io';

import 'package:master_bean_core/master_bean_core.dart';

/// CLI 语言覆盖选项的可选值（文档/错误提示用）。
const List<String> supportedCliLanguageValues = ['zh', 'en', 'system'];

/// 解析 CLI 语言覆盖失败的原因。
enum CliLanguageErrorKind {
  missingOptionValue,
  invalidOptionValue,
  invalidEnvironmentValue,
}

/// CLI 语言覆盖错误：在最终回退语言下生成对应语言的提示。
class CliLanguageError {
  final CliLanguageErrorKind kind;
  final String? value;

  const CliLanguageError(this.kind, [this.value]);
}

/// 语言解析结果：[language] 为最终有效输出语言；[error] 非空表示显式覆盖值
/// 非法，调用方应输出本地化错误并以用法错误退出码结束。
class CliLanguageResolution {
  final DataLanguage language;
  final CliLanguageError? error;

  const CliLanguageResolution(this.language, {this.error});

  bool get hasError => error != null;
}

/// 解析单个显式语言值（`zh`、`en`、`system` 或带地区后缀的 BCP 47 代码）。
///
/// 返回 `null` 表示不支持该值。`system` 按 [platformLocale]（默认
/// `Platform.localeName`）解析：英文（`en*`）使用英文，其余及不支持的语言
/// 回退中文，与 ADR-0021 一致。
DataLanguage? parseCliLanguageValue(String raw, {String? platformLocale}) {
  final value = raw.trim().toLowerCase();
  if (value.isEmpty) return null;
  if (value == 'system') {
    return resolveSystemLanguage(platformLocale);
  }
  final primary = value.split(RegExp(r'[-_.@]')).first;
  if (primary == 'zh') return DataLanguage.zh;
  if (primary == 'en') return DataLanguage.en;
  return null;
}

/// 按系统语言名称解析有效语言；非英文一律回退中文。
DataLanguage resolveSystemLanguage([String? localeName]) {
  final raw = localeName ?? Platform.localeName;
  final primary = raw.trim().toLowerCase().split(RegExp(r'[-_.@]')).first;
  return primary == 'en' ? DataLanguage.en : DataLanguage.zh;
}

/// 解析本次 CLI 调用的有效输出语言（见 ADR-0025）。
///
/// 优先级：
/// 1. 命令行全局选项 `--lang`；
/// 2. `runMbean` 的显式 `errorLanguage` 参数（兼容既有调用方/测试）；
/// 3. 环境变量 `MBEAN_LANG`；
/// 4. 统一配置文件 `locale.language`（缺省或没有 `locale` 分区时保持中文默认）；
/// 5. 默认中文。
///
/// 显式覆盖值非法时不静默忽略：返回 [CliLanguageResolution.error]，并按更低
/// 优先级解析出用于显示错误提示的 [CliLanguageResolution.language]。
CliLanguageResolution resolveCliLanguage(
  List<String> args, {
  Map<String, String>? environment,
  String? configPath,
  String? platformLocale,
  DataLanguage? legacyLanguage,
}) {
  final env = environment ?? Platform.environment;
  final locale = platformLocale ?? Platform.localeName;

  final option = _extractLangOption(args);
  if (option.found) {
    if (option.missingValue) {
      final fallback = _resolveFallback(
        env: env,
        configPath: configPath,
        platformLocale: locale,
        legacyLanguage: legacyLanguage,
      );
      return CliLanguageResolution(
        fallback,
        error: const CliLanguageError(CliLanguageErrorKind.missingOptionValue),
      );
    }
    final raw = option.value!;
    final parsed = parseCliLanguageValue(raw, platformLocale: locale);
    if (parsed != null) return CliLanguageResolution(parsed);
    final fallback = _resolveFallback(
      env: env,
      configPath: configPath,
      platformLocale: locale,
      legacyLanguage: legacyLanguage,
    );
    return CliLanguageResolution(
      fallback,
      error: CliLanguageError(CliLanguageErrorKind.invalidOptionValue, raw),
    );
  }

  if (legacyLanguage != null) {
    return CliLanguageResolution(legacyLanguage);
  }

  final envRaw = env['MBEAN_LANG'];
  if (envRaw != null && envRaw.trim().isNotEmpty) {
    final parsed = parseCliLanguageValue(envRaw, platformLocale: locale);
    if (parsed != null) return CliLanguageResolution(parsed);
    return CliLanguageResolution(
      _resolveConfigOrDefault(configPath, locale),
      error: CliLanguageError(
        CliLanguageErrorKind.invalidEnvironmentValue,
        envRaw,
      ),
    );
  }

  return CliLanguageResolution(_resolveConfigOrDefault(configPath, locale));
}

DataLanguage _resolveFallback({
  required Map<String, String> env,
  required String? configPath,
  required String platformLocale,
  required DataLanguage? legacyLanguage,
}) {
  if (legacyLanguage != null) return legacyLanguage;
  final envRaw = env['MBEAN_LANG'];
  if (envRaw != null && envRaw.trim().isNotEmpty) {
    final parsed = parseCliLanguageValue(
      envRaw,
      platformLocale: platformLocale,
    );
    if (parsed != null) return parsed;
  }
  return _resolveConfigOrDefault(configPath, platformLocale);
}

DataLanguage _resolveConfigOrDefault(
  String? configPath,
  String platformLocale,
) {
  final path = configPath ?? LocaleConfig.defaultConfigPath();
  final root = AppConfig.readFile(path: path);
  final section = root['locale'];
  if (section is! Map) return DataLanguage.zh;
  final config = LocaleConfig.load(path: path);
  return switch (config.language) {
    LocaleConfig.english => DataLanguage.en,
    LocaleConfig.chinese => DataLanguage.zh,
    LocaleConfig.system => resolveSystemLanguage(platformLocale),
    _ => DataLanguage.zh,
  };
}

class _LangOption {
  final bool found;
  final bool missingValue;
  final String? value;

  const _LangOption({
    this.found = false,
    this.missingValue = false,
    this.value,
  });
}

_LangOption _extractLangOption(List<String> args) {
  var found = false;
  var missingValue = false;
  String? value;
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--') break;
    if (arg == '--lang') {
      found = true;
      if (i + 1 >= args.length) {
        missingValue = true;
        value = null;
      } else {
        value = args[++i];
        missingValue = false;
      }
    } else if (arg.startsWith('--lang=')) {
      found = true;
      value = arg.substring('--lang='.length);
      missingValue = false;
    }
  }
  return _LangOption(found: found, missingValue: missingValue, value: value);
}
