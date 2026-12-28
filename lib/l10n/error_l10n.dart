import 'package:material_ui/material_ui.dart';
import 'package:master_bean_core/master_bean_core.dart';

import 'app_localizations.dart';

/// 把 core / controller 抛出的结构化错误按当前界面语言格式化（ADR-0023）。
///
/// 中文界面返回中文模板，英文界面按错误码返回英文模板；未迁移的旧异常或
/// 未知错误回退为原始 message/toString，不做中文文案正则匹配，避免漏译与
/// 丢失原始信息。
extension CoreErrorL10n on BuildContext {
  DataLanguage get _errorLanguage =>
      l10n.isEnglish ? DataLanguage.en : DataLanguage.zh;

  String localizeError(Object error) =>
      formatCoreError(error, language: _errorLanguage);

  /// 本地化 core 结构化消息（如投资持仓警告）。
  String localizeCoreError(CoreError error) => error.messageIn(_errorLanguage);

  /// 本地化金额脱敏提示。
  String localizeMaskIssue(LlmMaskIssue issue) =>
      issue.localizedMessage(_errorLanguage);
}
