/// 写入账本的默认数据语言（账户别名、自动摘要等，见 ADR-0022）。
///
/// 仅影响新建数据；界面切换语言不会翻译或改写账本已有内容。
/// 未传语言或无法识别时回退中文，保持既有调用方与测试的默认行为。
enum DataLanguage {
  zh,
  en;

  /// 从 BCP 47 语言代码（如 `zh`、`zh-CN`、`en`、`en-US`）解析默认数据语言。
  static DataLanguage fromCode(String? languageCode) {
    final primary = (languageCode ?? '')
        .trim()
        .toLowerCase()
        .split(RegExp('[-_]'))
        .first;
    return primary == 'en' ? DataLanguage.en : DataLanguage.zh;
  }

  bool get isEnglish => this == DataLanguage.en;

  /// 按当前数据语言在中文原文与英文文案间选择。
  String pick({required String zh, required String en}) => isEnglish ? en : zh;
}
