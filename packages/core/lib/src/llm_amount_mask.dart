import 'data_language.dart';
import 'errors.dart';

/// 一句话记账的本地金额脱敏。
///
/// 只把金额数字替换为占位符，原始数字不会发送给 LLM。模型返回占位符后，
/// 由 [LlmMaskedInput.restore] 在本地还原，再交给既有金额校验流程。
///
/// 识别采用“宁可暂停，不可静默猜错”的策略：遇到无法安全处理的金额格式时，
/// [LlmAmountMasker.mask] 会返回带 [LlmMaskIssue] 的结果，调用方默认不应发送。
final class LlmMaskedInput {
  /// 可发送给 LLM 的文本。
  final String text;

  final Map<String, String> _amounts;

  /// 本地无法可靠处理的内容；非空表示默认不应发送。
  final List<LlmMaskIssue> issues;

  const LlmMaskedInput._(this.text, this._amounts, this.issues);

  /// 不脱敏的原文（仅用于显式关闭脱敏或用户明确同意时）。
  factory LlmMaskedInput.raw(String text) =>
      LlmMaskedInput._(text, const {}, const []);

  bool get hasMaskedAmounts => _amounts.isNotEmpty;

  /// 是否存在需要用户确认的问题。
  bool get hasIssues => issues.isNotEmpty;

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

/// 脱敏时检测到的问题类型。
enum LlmMaskIssueKind {
  /// 数字格式无法安全识别，例如不规范的千分位。
  invalidNumberFormat,

  /// 识别为金额，但本地暂不支持其单位或数量级。
  unsupportedAmountUnit,

  /// 文本有货币单位，却没有识别出可脱敏的阿拉伯数字金额。
  unrecognizedAmount,
}

/// 一条本地脱敏提示，供 GUI/CLI 在不发送请求的情况下展示给用户。
final class LlmMaskIssue {
  final LlmMaskIssueKind kind;

  /// 本地无法安全处理的片段，仅用于本地提示，不进入远端请求。
  final String snippet;

  /// 结构化错误（错误码 + 展示参数）；旧调用方仅传 [message] 时回退原文。
  final CoreError? error;

  final String? _legacyMessage;

  const LlmMaskIssue({
    required this.kind,
    required this.snippet,
    this.error,
    String? message,
  }) : _legacyMessage = message;

  CoreError get _resolvedError =>
      error ??
      (_legacyMessage != null
          ? CoreError(CoreErrorCode.rawMessage, {'message': _legacyMessage})
          : _fallbackError);

  CoreError get _fallbackError => switch (kind) {
    LlmMaskIssueKind.invalidNumberFormat => CoreError(
      CoreErrorCode.maskInvalidNumberFormat,
      {'value': snippet},
    ),
    LlmMaskIssueKind.unsupportedAmountUnit => CoreError(
      CoreErrorCode.maskUnsupportedAmountUnit,
      {'value': snippet},
    ),
    LlmMaskIssueKind.unrecognizedAmount => const CoreError(
      CoreErrorCode.maskUnrecognizedAmount,
    ),
  };

  /// 兼容旧调用方：中文提示文案。
  String get message => _resolvedError.zhMessage;

  String localizedMessage(DataLanguage language) =>
      _resolvedError.messageIn(language);
}

/// 默认阻止请求：调用方需明确询问用户，是否仅本次发送原始描述。
final class LlmAmountMaskingException
    implements Exception, CoreStructuredError {
  final List<LlmMaskIssue> issues;

  const LlmAmountMaskingException(this.issues);

  @override
  CoreError get coreError => CoreError(CoreErrorCode.amountMaskingIncomplete, {
    'details': issues.map((issue) => issue.message).join('；'),
  });

  @override
  String messageIn(DataLanguage language) {
    final separator = language.isEnglish ? '; ' : '；';
    final details = issues
        .map((issue) => issue.localizedMessage(language))
        .join(separator);
    return CoreError(CoreErrorCode.amountMaskingIncomplete, {
      'details': details,
    }).messageIn(language);
  }

  @override
  String toString() => messageIn(DataLanguage.zh);
}

/// 基于本地规则的金额脱敏器，不调用网络或 LLM。
///
/// 明确带货币符号/单位的数字一定会脱敏；无单位数字也会脱敏，但日期、时间、
/// 常见数量（如“2 杯”）和紧贴英文单词的型号数字（如 iPhone17）会保留。
///
/// 无法安全处理的金额不会被部分替换，而是通过 [LlmMaskedInput.issues] 暴露，
/// 以免把金额拆成多个片段后发送或还原出错误数值。
final class LlmAmountMasker {
  static final _number = RegExp(r'(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?|\.\d+');
  static final _validNumber = RegExp(
    r'^(?:(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?|\.\d+)$',
  );

  /// 完整日期/时间片段，其中的数字不按金额处理。
  static final _dateOrTime = RegExp(
    r'\d{1,2}[-/]\d{1,2}[-/]\d{2,4}'
    r'|\d{4}[-/]\d{1,2}[-/]\d{1,2}'
    r'|\d{1,2}[-/]\d{1,2}'
    r'|\d{1,2}:\d{2}(?::\d{2})?'
    r'|\d{1,2}(?:点|时)\d{1,2}分',
  );

  /// 英文月份名称（全称与常见缩写，忽略大小写）。
  static const _monthPattern =
      r'(?:January|February|March|April|May|June|July|August|September|October|November|December|Sept|Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sep|Oct|Nov|Dec)';

  /// 英文日期：`Dec 25`、`Dec 25th, 2026`、`Dec-25-2026` 等。
  static final _monthFirstDate = RegExp(
    '(?<![A-Za-z])$_monthPattern\\.?[\\s-]+\\d{1,2}(?:st|nd|rd|th)?'
    '(?:,?\\s+|\\s*-\\s*)\\d{4}(?![A-Za-z0-9])'
    '|(?<![A-Za-z])$_monthPattern\\.?[\\s-]+\\d{1,2}(?:st|nd|rd|th)?'
    '(?![A-Za-z0-9])',
    caseSensitive: false,
  );

  /// 英文日期：`25 Dec`、`25th December 2026`、`25 of Dec`、`25-Dec-2026` 等。
  static final _dayFirstDate = RegExp(
    '(?<![A-Za-z0-9])\\d{1,2}(?:st|nd|rd|th)?[\\s-]+(?:of\\s+)?'
    '$_monthPattern\\.?(?:,?\\s+|\\s*-\\s*)\\d{4}(?![A-Za-z0-9])'
    '|(?<![A-Za-z0-9])\\d{1,2}(?:st|nd|rd|th)?[\\s-]+(?:of\\s+)?'
    '$_monthPattern\\.?(?![A-Za-z0-9])',
    caseSensitive: false,
  );

  /// 英文月份加年份：`May 2026`、`December, 2026`、`Dec-2026`。
  static final _monthYearDate = RegExp(
    '(?<![A-Za-z])$_monthPattern\\.?[\\s-]+\\d{4}(?![0-9])'
    '|(?<![A-Za-z])$_monthPattern\\.?,\\s*\\d{4}(?![0-9])',
    caseSensitive: false,
  );

  /// 英文序数日期：`25th`、`1st`、`2nd`、`3rd`。
  static final _ordinalDate = RegExp(
    r'(?<![A-Za-z0-9])\d{1,2}(?:st|nd|rd|th)(?![A-Za-z0-9])',
    caseSensitive: false,
  );

  /// 英文时间：`12:30 pm`、`5pm`、`5 pm`、`9 a.m.`。
  static final _englishTime = RegExp(
    r'(?<![A-Za-z0-9])\d{1,2}(?::\d{2}(?::\d{2})?)?\s*(?:a\.?m\.?|p\.?m\.?)(?![A-Za-z])',
    caseSensitive: false,
  );

  /// 版本号、IP 等由多个点分隔的数字，避免误报为金额或格式错误。
  static final _versionLike = RegExp(r'\d+(?:\.\d+){2,}');

  /// 数字后的中文数量级。当前不自动换算，遇到时暂停并让用户改写。
  static final _magnitude = RegExp(r'^(万|亿|千|百)');

  /// 数字后的角/分等子单位，或“美分”等暂不支持的外币子单位。
  static final _unsupportedSubunit = RegExp(r'^(?:角|毛|分钱|分(?!钟)|[美欧英日港]分)');

  /// 科学计数法或 `2k` 这类本地不会自动换算的写法。
  static final _scientificTail = RegExp(r'^[eE][+-]?\d+');
  static final _asciiLetter = RegExp(r'^[A-Za-z]');

  /// 中文数字金额，例如“三十五元”“两万元”“五角”“三分钱”。
  static final _chineseAmount = RegExp(
    r'[零〇一二两三四五六七八九十百千万亿]+(?:元|块|圆|角|毛|分钱?)',
  );

  /// 没有货币单位、但以中文数量级结尾的金额，例如“工资两万”。
  static final _chineseBareMagnitude = RegExp(
    r'[零〇一二两三四五六七八九十百]+(?:万|亿)(?=\s*(?:$|[，,。；;！!？?]))',
  );

  /// 没有阿拉伯数字时，也据此判断文本中是否明确出现了货币语境。
  static final _currencySignal = RegExp(
    r'元|块|圆|角|毛|分钱|人民币|[¥￥$€£₩]'
    r'|(?<![A-Za-z])(?:CNY|RMB|USD|EUR|GBP|JPY|HKD|CAD|AUD|SGD|KRW'
    r'|yuan|dollars?|euros?|pounds?|yen)(?![A-Za-z])'
    r'|[零〇一二两三四五六七八九十百千万亿]+(?:万|亿)(?=\s*(?:$|[，,。；;！!？?]))',
    caseSensitive: false,
  );

  static const _currencyPrefix = ['¥', '￥', r'$', '€', '£', '₩'];
  static const _currencyWords = [
    '人民币',
    'CNY',
    'RMB',
    'USD',
    'EUR',
    'GBP',
    'JPY',
    'HKD',
    'CAD',
    'AUD',
    'SGD',
    'KRW',
    'yuan',
    'dollars',
    'dollar',
    'euros',
    'euro',
    'pounds',
    'pound',
    'yen',
  ];
  static const _currencySuffix = ['元', '块', '圆'];

  /// 常见时间、日期和数量单位（中文前缀匹配）。它们前面的数字不作为价格脱敏。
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
  ];

  /// 英文数量/时间/度量单位（忽略大小写，按完整单词边界匹配）。
  static const _englishNonAmountUnits = [
    'kg',
    'kilogram',
    'kilograms',
    'g',
    'gram',
    'grams',
    'mg',
    'milligram',
    'milligrams',
    'ml',
    'milliliter',
    'milliliters',
    'millilitre',
    'millilitres',
    'l',
    'liter',
    'liters',
    'litre',
    'litres',
    'km',
    'kilometer',
    'kilometers',
    'kilometre',
    'kilometres',
    'm',
    'meter',
    'meters',
    'metre',
    'metres',
    'cm',
    'centimeter',
    'centimeters',
    'centimetre',
    'centimetres',
    'mm',
    'millimeter',
    'millimeters',
    'inch',
    'inches',
    'ft',
    'foot',
    'feet',
    'yd',
    'yard',
    'yards',
    'mi',
    'mile',
    'miles',
    'lb',
    'lbs',
    'oz',
    'ounce',
    'ounces',
    'ton',
    'tons',
    'tonne',
    'tonnes',
    'gallon',
    'gallons',
    'gal',
    'hour',
    'hours',
    'hr',
    'hrs',
    'minute',
    'minutes',
    'min',
    'mins',
    'second',
    'seconds',
    'sec',
    'secs',
    'day',
    'days',
    'week',
    'weeks',
    'wk',
    'wks',
    'month',
    'months',
    'mo',
    'mos',
    'year',
    'years',
    'yr',
    'yrs',
    'cup',
    'cups',
    'item',
    'items',
    'pc',
    'pcs',
    'piece',
    'pieces',
    'person',
    'persons',
    'people',
    'child',
    'children',
    'bottle',
    'bottles',
    'box',
    'boxes',
    'can',
    'cans',
    'glass',
    'glasses',
    'pack',
    'packs',
    'bag',
    'bags',
    'sheet',
    'sheets',
    'slice',
    'slices',
    'pair',
    'pairs',
    'set',
    'sets',
    'unit',
    'units',
    'share',
    'shares',
    'lot',
    'lots',
    'ticket',
    'tickets',
    'serving',
    'servings',
    'meal',
    'meals',
    'dish',
    'dishes',
    'night',
    'nights',
    'room',
    'rooms',
    'seat',
    'seats',
    'page',
    'pages',
    'time',
    'times',
    'dozen',
    'dozens',
    'degree',
    'degrees',
    'percent',
    'pct',
  ];

  static LlmMaskedInput mask(String input) {
    final protectedRanges = [
      for (final match in _dateOrTime.allMatches(input))
        (start: match.start, end: match.end),
      for (final match in _monthFirstDate.allMatches(input))
        (start: match.start, end: match.end),
      for (final match in _dayFirstDate.allMatches(input))
        (start: match.start, end: match.end),
      for (final match in _monthYearDate.allMatches(input))
        (start: match.start, end: match.end),
      for (final match in _ordinalDate.allMatches(input))
        (start: match.start, end: match.end),
      for (final match in _englishTime.allMatches(input))
        (start: match.start, end: match.end),
      for (final match in _versionLike.allMatches(input))
        (start: match.start, end: match.end),
    ];
    final runs = _numericRuns(input).toList();
    final issues = <LlmMaskIssue>[];
    final blockedRanges = <({int start, int end})>[];
    final seenIssues = <String>{};

    bool addIssue(LlmMaskIssueKind kind, String snippet, CoreError error) {
      final key = '${kind.name}\u0000$snippet';
      if (!seenIssues.add(key)) return false;
      issues.add(LlmMaskIssue(kind: kind, snippet: snippet, error: error));
      return true;
    }

    for (final match in _chineseAmount.allMatches(input)) {
      addIssue(
        LlmMaskIssueKind.unrecognizedAmount,
        match.group(0)!,
        CoreError(CoreErrorCode.maskChineseAmountUnsupported, {
          'value': match.group(0)!,
        }),
      );
    }
    for (final match in _chineseBareMagnitude.allMatches(input)) {
      addIssue(
        LlmMaskIssueKind.unrecognizedAmount,
        match.group(0)!,
        CoreError(CoreErrorCode.maskChineseAmountUnsupported, {
          'value': match.group(0)!,
        }),
      );
    }

    for (final run in runs) {
      if (_isProtected(run, protectedRanges)) continue;
      final after = input.substring(run.end).trimLeft();

      if (!_validNumber.hasMatch(run.source)) {
        addIssue(
          LlmMaskIssueKind.invalidNumberFormat,
          run.source,
          CoreError(CoreErrorCode.maskInvalidNumberFormat, {
            'value': run.source,
          }),
        );
        blockedRanges.add((start: run.start, end: run.end));
        continue;
      }

      final rawAfter = input.substring(run.end);
      final scientific = _scientificTail.firstMatch(rawAfter);
      if (scientific != null) {
        final value = '${run.source}${scientific.group(0)}';
        addIssue(
          LlmMaskIssueKind.invalidNumberFormat,
          value,
          CoreError(CoreErrorCode.maskUnsupportedScientificNotation, {
            'value': value,
          }),
        );
        blockedRanges.add((start: run.start, end: run.end + scientific.end));
        continue;
      }

      final magnitude = _magnitude.firstMatch(after);
      if (magnitude != null &&
          _isAmount(input, run.start, run.end, protectedRanges)) {
        final rest = after.substring(magnitude.end).trimLeft();
        if (_looksLikeQuantity(rest)) {
          // “2万人”“2万台”是数量，不是金额，整体保留即可。
          blockedRanges.add((start: run.start, end: run.end));
        } else {
          final value = '${run.source}${magnitude.group(0)}';
          addIssue(
            LlmMaskIssueKind.unsupportedAmountUnit,
            value,
            CoreError(CoreErrorCode.maskUnsupportedAmountNotation, {
              'value': value,
            }),
          );
          blockedRanges.add((start: run.start, end: run.end));
        }
      }

      final subunit = _unsupportedSubunit.firstMatch(after);
      if (subunit != null) {
        addIssue(
          LlmMaskIssueKind.unsupportedAmountUnit,
          '${run.source}${subunit.group(0)}',
          CoreError(CoreErrorCode.maskUnsupportedAmountUnit, {
            'value': subunit.group(0)!,
          }),
        );
        blockedRanges.add((start: run.start, end: run.end));
      }

      final letter = _asciiLetter.firstMatch(after);
      if (letter != null &&
          _isAmount(input, run.start, run.end, protectedRanges) &&
          !_currencyWords.any((word) => _startsWithIgnoreCase(after, word))) {
        addIssue(
          LlmMaskIssueKind.unsupportedAmountUnit,
          '${run.source}${letter.group(0)}',
          CoreError(CoreErrorCode.maskUnsupportedLetterAfterNumber, {
            'value': letter.group(0)!,
          }),
        );
        blockedRanges.add((start: run.start, end: run.end));
      }
    }

    final buffer = StringBuffer();
    final amounts = <String, String>{};
    var cursor = 0;
    for (final match in _number.allMatches(input)) {
      if (!_isAmount(input, match.start, match.end, protectedRanges) ||
          _overlapsBlocked(match.start, match.end, blockedRanges)) {
        continue;
      }
      buffer.write(input.substring(cursor, match.start));
      final token = '__MB_AMOUNT_${amounts.length + 1}__';
      amounts[token] = match.group(0)!;
      buffer.write(token);
      cursor = match.end;
    }

    if (amounts.isEmpty && issues.isEmpty) {
      final marker = _currencySignal.firstMatch(input);
      if (marker != null) {
        addIssue(
          LlmMaskIssueKind.unrecognizedAmount,
          marker.group(0)!,
          const CoreError(CoreErrorCode.maskUnrecognizedAmount),
        );
      }
    }

    if (amounts.isEmpty) {
      return LlmMaskedInput._(input, const {}, issues);
    }
    buffer.write(input.substring(cursor));
    return LlmMaskedInput._(buffer.toString(), amounts, issues);
  }

  /// 扫描一个完整的数字串。逗号和点只有后面紧跟数字时才算数字内部字符，
  /// 因此“午饭35,打车20.”中的逗号和句末点仍作为普通标点。
  static Iterable<({int start, int end, String source})> _numericRuns(
    String input,
  ) sync* {
    var i = 0;
    while (i < input.length) {
      final current = input[i];
      final dotStart =
          current == '.' && i + 1 < input.length && _isDigit(input[i + 1]);
      if (!_isDigit(current) && !dotStart) {
        i++;
        continue;
      }

      final start = i;
      if (dotStart) {
        i += 2;
      } else {
        while (i < input.length && _isDigit(input[i])) {
          i++;
        }
      }
      while (i < input.length) {
        final separator = input[i];
        if (separator != ',' && separator != '.') break;
        var next = i + 1;
        while (next < input.length &&
            (input[next] == ',' || input[next] == '.')) {
          next++;
        }
        if (next >= input.length || !_isDigit(input[next])) break;
        i = next + 1;
        while (i < input.length && _isDigit(input[i])) {
          i++;
        }
      }
      yield (start: start, end: i, source: input.substring(start, i));
    }
  }

  static bool _isProtected(
    ({int start, int end, String source}) run,
    List<({int start, int end})> protectedRanges,
  ) {
    for (final range in protectedRanges) {
      if (run.start >= range.start && run.end <= range.end) return true;
    }
    return _versionLike.hasMatch(run.source);
  }

  static bool _overlapsBlocked(
    int start,
    int end,
    List<({int start, int end})> blockedRanges,
  ) {
    for (final range in blockedRanges) {
      if (start < range.end && end > range.start) return true;
    }
    return false;
  }

  /// 数量级后仍跟数量单位时（如“2万人”），不要当成金额。
  static bool _looksLikeQuantity(String rest) =>
      rest.isNotEmpty && _startsWithQuantityUnit(rest);

  /// [trimmedAfter] 是否以时间/数量/度量单位开头（中文按前缀，英文按完整单词）。
  static bool _startsWithQuantityUnit(String trimmedAfter) {
    if (trimmedAfter.isEmpty) return false;
    for (final unit in _nonAmountSuffix) {
      if (trimmedAfter.startsWith(unit)) return true;
    }
    final lower = trimmedAfter.toLowerCase();
    for (final unit in _englishNonAmountUnits) {
      if (!lower.startsWith(unit)) continue;
      if (lower.length == unit.length) return true;
      final next = lower.codeUnitAt(unit.length);
      final isAsciiLetter =
          (next >= 97 && next <= 122) || (next >= 65 && next <= 90);
      if (!isAsciiLetter) return true;
    }
    return false;
  }

  static bool _isAmount(
    String input,
    int start,
    int end,
    List<({int start, int end})> protectedRanges,
  ) {
    for (final range in protectedRanges) {
      if (start >= range.start && end <= range.end) return false;
    }

    final before = input.substring(0, start);
    final after = input.substring(end);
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
    if (previous == '.' && start >= 2 && _isDigit(input[start - 2])) {
      return false;
    }
    if (next == '.' && end + 1 < input.length && _isDigit(input[end + 1])) {
      return false;
    }
    if ((previous == ',' && start >= 2 && _isDigit(input[start - 2])) ||
        (next == ',' && end + 1 < input.length && _isDigit(input[end + 1]))) {
      return false;
    }

    // iPhone17、GPT5 等紧贴英文单词的数字更可能是型号而不是金额。
    if (RegExp(r'[A-Za-z]').hasMatch(previous)) return false;

    // 日期、时间和常见数量使用单位表达，不按金额处理。
    if (_startsWithQuantityUnit(trimmedAfter)) {
      return false;
    }
    return true;
  }

  static bool _isDigit(String value) {
    if (value.length != 1) return false;
    final code = value.codeUnitAt(0);
    return code >= 48 && code <= 57;
  }

  static bool _endsWithIgnoreCase(String value, String suffix) =>
      value.length >= suffix.length &&
      value.substring(value.length - suffix.length).toLowerCase() ==
          suffix.toLowerCase();

  static bool _startsWithIgnoreCase(String value, String prefix) =>
      value.length >= prefix.length &&
      value.substring(0, prefix.length).toLowerCase() == prefix.toLowerCase();
}
