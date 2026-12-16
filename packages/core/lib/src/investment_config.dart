import 'app_config.dart';
import 'investment.dart';

/// 投资展示设置。默认按市值统计。
///
/// 配置保存在统一配置文件 `~/.master_bean/config.json` 的 `investment` 分区，
/// 同时兼容读取旧版独立文件 `investment.json`。
class InvestmentConfig {
  final ValuationBasis basis;

  const InvestmentConfig({this.basis = ValuationBasis.market});

  factory InvestmentConfig.fromJson(Map<String, dynamic> json) {
    return InvestmentConfig(
      basis: json['basis'] == 'cost'
          ? ValuationBasis.cost
          : ValuationBasis.market,
    );
  }

  Map<String, dynamic> toJson() => {'basis': basis.name};

  /// 统一配置文件路径覆盖（兼容旧调用方；等价于 [AppConfig.configPathOverride]）。
  static String? get configPathOverride => AppConfig.configPathOverride;

  static set configPathOverride(String? value) =>
      AppConfig.configPathOverride = value;

  static String defaultConfigPath() => AppConfig.defaultConfigPath();

  static InvestmentConfig load({String? path}) {
    final filePath = path ?? defaultConfigPath();
    final root = AppConfig.readFile(path: filePath);
    final section = root['investment'];
    if (section is Map) {
      try {
        return InvestmentConfig.fromJson(Map<String, dynamic>.from(section));
      } on Object {
        return const InvestmentConfig();
      }
    }

    // 兼容直接读取旧版 investment.json（顶层 basis）。
    if (root.containsKey('basis')) {
      try {
        return InvestmentConfig.fromJson(root);
      } on Object {
        return const InvestmentConfig();
      }
    }

    final legacy = AppConfig.readLegacyFile(filePath, 'investment.json');
    if (legacy != null) {
      try {
        return InvestmentConfig.fromJson(legacy);
      } on Object {
        return const InvestmentConfig();
      }
    }
    return const InvestmentConfig();
  }

  void save({String? path}) {
    AppConfig.updateFile((root) {
      root.remove('basis');
      root['investment'] = toJson();
    }, path: path ?? defaultConfigPath());
  }
}
