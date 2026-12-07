import 'dart:convert';
import 'dart:io';

import 'investment.dart';

/// 投资展示设置。默认按市值统计。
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

  /// 移动端由 GUI 指向应用文档目录。
  static String? configPathOverride;

  static String defaultConfigPath() {
    final override = configPathOverride;
    if (override != null) return override;
    final home =
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    return '$home/.master_bean/investment.json';
  }

  static InvestmentConfig load({String? path}) {
    final file = File(path ?? defaultConfigPath());
    if (!file.existsSync()) return const InvestmentConfig();
    try {
      return InvestmentConfig.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
      );
    } on Object {
      return const InvestmentConfig();
    }
  }

  void save({String? path}) {
    final file = File(path ?? defaultConfigPath());
    file.createSync(recursive: true);
    file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(toJson())}\n',
    );
  }
}
