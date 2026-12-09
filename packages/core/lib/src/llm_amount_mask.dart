/// 一句话记账的本地金额脱敏。
///
/// 只把金额数字替换为占位符，原始数字不会发送给 LLM。模型返回占位符后，
/// 由 [LlmMaskedInput.restore] 在本地还原，再交给既有金额校验流程。
final class LlmMaskedInput {
  /// 可发送给 LLM 的文本。
  final String text;

  final Map<String, String> _amounts;

  const LlmMaskedInput._(this.text, this._amounts);

  /// 不脱敏的原文（仅用于显式关闭脱敏时）。
  factory LlmMaskedInput.raw(String text) => LlmMaskedInput._(text, const {});

  bool get hasMaskedAmounts => _amounts.isNotEmpty;

  /// 在 LLM 输出中还原金额。千分位逗号在此移除，以符合 Decimal 的字面量格式。
  String restore(String content) {
    var restored = content;
    for (final entry in _amounts.entries) {
      restored = restored.replaceAll(
        entry.key,
        entry.value.replaceAll(',', ''),
      );
    }
    return restored;
  }
}

/// 基于本地规则的金额脱敏器，不调用网络或 LLM。
///
/// 明确带货币符号/单位的数字一定会脱敏；无单位数字也会脱敏，但日期、时间、
/// 常见数量（如“2 杯”）和紧贴英文单词的型号数字（如 iPhone17）会保留。
final class LlmAmountMasker {
  static final _number = RegExp(r'(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?|\.\d+');

  /// 完整日期/时间片段，其中的数字不按金额处理。
  static final _dateOrTime = RegExp(
    r'\d{4}[-/]\d{1,2}[-/]\d{1,2}'
    r'|\d{1,2}[-/]\d{1,2}'
    r'|\d{1,2}:\d{2}(?::\d{2})?',
  );

  static const _currencyPrefix = ['¥', '￥', r'$', '€', '£'];
  static const _currencyWords = [
    '人民币',
    'CNY',
    'RMB',
    'USD',
    'EUR',
    'GBP',
    'JPY',
    'HKD',
  ];
  static const _currencySuffix = ['元', '块', '圆'];

  /// 常见时间、日期和数量单位。它们后面的数字不作为价格脱敏。
  static const _nonAmountSuffix = [
    '年',
    '月',
    '日',
    '号',
    '点',
    '时',
    '分',
    '秒',
    '杯',
    '个',
    '位',
    '人',
    '名',
    '斤',
    '公斤',
    '千克',
    '克',
    '两',
    '升',
    '毫升',
    '米',
    '厘米',
    '公里',
    '件',
    '张',
    '本',
    '台',
    '部',
    '次',
    '笔',
    '单',
    '双',
    '包',
    '盒',
    '瓶',
    '支',
    '只',
    '条',
    '套',
    '颗',
    '粒',
    '度',
    '折',
    '成',
    '%',
    '％',
    'kg',
    'KG',
    'g',
    'G',
    'ml',
    'ML',
    'l',
    'L',
    'km',
    'KM',
  ];

  static LlmMaskedInput mask(String input) {
    final protectedRanges = [
      for (final match in _dateOrTime.allMatches(input))
        (start: match.start, end: match.end),
    ];
    final buffer = StringBuffer();
    final amounts = <String, String>{};
    var cursor = 0;
    for (final match in _number.allMatches(input)) {
      if (!_isAmount(input, match, protectedRanges)) continue;
      buffer.write(input.substring(cursor, match.start));
      final token = '__MB_AMOUNT_${amounts.length + 1}__';
      amounts[token] = match.group(0)!;
      buffer.write(token);
      cursor = match.end;
    }
    if (amounts.isEmpty) return LlmMaskedInput.raw(input);
    buffer.write(input.substring(cursor));
    return LlmMaskedInput._(buffer.toString(), amounts);
  }

  static bool _isAmount(
    String input,
    RegExpMatch match,
    List<({int start, int end})> protectedRanges,
  ) {
    for (final range in protectedRanges) {
      if (match.start >= range.start && match.end <= range.end) return false;
    }

    final before = input.substring(0, match.start);
    final after = input.substring(match.end);
    final previous = before.isEmpty ? '' : before[before.length - 1];
    final next = after.isEmpty ? '' : after[0];
    final trimmedBefore = before.trimRight();
    final trimmedAfter = after.trimLeft();

    // 明确带货币符号、代码或单位的数字一定是金额。
    if (_currencyPrefix.any((symbol) => trimmedBefore.endsWith(symbol)) ||
        _currencyWords.any(
          (word) => _endsWithIgnoreCase(trimmedBefore, word),
        ) ||
        _currencySuffix.any((word) => trimmedAfter.startsWith(word)) ||
        _currencyWords.any(
          (word) => _startsWithIgnoreCase(trimmedAfter, word),
        )) {
      return true;
    }

    // 避免命中更长数字、版本号或紧邻编号中的片段。
    if (_isDigit(previous) || _isDigit(next)) return false;
    if (previous == '.' &&
        match.start >= 2 &&
        _isDigit(input[match.start - 2])) {
      return false;
    }
    if (next == '.' &&
        match.end + 1 < input.length &&
        _isDigit(input[match.end + 1])) {
      return false;
    }
    if ((previous == ',' &&
            match.start >= 2 &&
            _isDigit(input[match.start - 2])) ||
        (next == ',' &&
            match.end + 1 < input.length &&
            _isDigit(input[match.end + 1]))) {
      return false;
    }

    // iPhone17、GPT5 等紧贴英文单词的数字更可能是型号而不是金额。
    if (RegExp(r'[A-Za-z]').hasMatch(previous)) return false;

    // 日期、时间和常见数量使用单位表达，不按金额处理。
    if (_nonAmountSuffix.any((word) => trimmedAfter.startsWith(word))) {
      return false;
    }
    return true;
  }

  static bool _isDigit(String value) => RegExp(r'^\d$').hasMatch(value);

  static bool _endsWithIgnoreCase(String value, String suffix) =>
      value.length >= suffix.length &&
      value.substring(value.length - suffix.length).toLowerCase() ==
          suffix.toLowerCase();

  static bool _startsWithIgnoreCase(String value, String prefix) =>
      value.length >= prefix.length &&
      value.substring(0, prefix.length).toLowerCase() == prefix.toLowerCase();
}
