/// beancount 双引号字符串的编码、解码与扫描。
///
/// 账本中所有字符串（交易收款方/摘要、成本 label、metadata 值等）都使用
/// 双引号包裹。用户输入或 LLM 返回内容可能包含 `\`、`"` 或换行，直接拼接
/// 会破坏条目结构，因此写入端统一调用 [encodeBeancountString]，读取端统一
/// 使用支持转义的扫描函数。
library;

import 'errors.dart';

/// metadata key 规则：小写字母开头，后续仅允许字母、数字、下划线与短横线。
///
/// 与解析器识别 metadata 行的规则保持一致，避免写入解析器读不到的 key 后
/// 静默丢失。
final RegExp _metadataKey = RegExp(r'^[a-z][A-Za-z0-9_-]*$');

final RegExp _metadataKeyPrefix = RegExp(r'^\s+([a-z][A-Za-z0-9_-]*):');

/// 是否为解析器支持的 metadata key。
bool isValidMetadataKey(String key) => _metadataKey.hasMatch(key);

/// 把任意文本编码为可安全放进 beancount 双引号字符串的内容。
///
/// 转义反斜杠与双引号；换行、回车、制表符等控制字符编码为 `\n`、`\r`、
/// `\t`、`\b`、`\f`，其余控制字符编码为 `\uXXXX`，保证序列化结果始终
/// 位于同一行。
String encodeBeancountString(String value) {
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    final escaped = switch (rune) {
      0x5C => r'\\',
      0x22 => r'\"',
      0x0A => r'\n',
      0x0D => r'\r',
      0x09 => r'\t',
      0x08 => r'\b',
      0x0C => r'\f',
      _ => null,
    };
    if (escaped != null) {
      buffer.write(escaped);
    } else if (rune < 0x20 || rune == 0x7F) {
      buffer.write('\\u${rune.toRadixString(16).padLeft(4, '0')}');
    } else {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString();
}

/// 解码 beancount 双引号字符串内部的转义（不含外层引号）。
///
/// 无法识别的转义保持原样，避免读取用户账本时丢数据。
String decodeBeancountString(String value) {
  final buffer = StringBuffer();
  var index = 0;
  while (index < value.length) {
    if (value[index] == r'\') {
      final decoded = _decodeEscapeAt(value, index);
      buffer.write(decoded.value);
      index = decoded.end;
    } else {
      buffer.write(value[index]);
      index++;
    }
  }
  return buffer.toString();
}

/// 从 [start]（必须指向开头的 `"`）解析一个双引号字符串。
///
/// 返回解码后的内容与结束后（右引号之后）的位置；引号未闭合时返回 null。
({String value, int end})? parseBeancountQuotedString(
  String source,
  int start,
) {
  if (start < 0 || start >= source.length || source[start] != '"') return null;
  final buffer = StringBuffer();
  var index = start + 1;
  while (index < source.length) {
    final char = source[index];
    if (char == '"') return (value: buffer.toString(), end: index + 1);
    if (char == r'\') {
      final decoded = _decodeEscapeAt(source, index);
      buffer.write(decoded.value);
      index = decoded.end;
    } else {
      buffer.write(char);
      index++;
    }
  }
  return null;
}

/// 扫描一行中的所有双引号字符串，支持 `\"`、`\\`、`\n` 等转义。
///
/// 未闭合的引号会被跳过，便于解析端保留原始行而不抛异常。
List<String> parseBeancountQuotedStrings(String line) {
  final values = <String>[];
  var index = 0;
  while (index < line.length) {
    if (line[index] != '"') {
      index++;
      continue;
    }
    final parsed = parseBeancountQuotedString(line, index);
    if (parsed == null) {
      index++;
      continue;
    }
    values.add(parsed.value);
    index = parsed.end;
  }
  return values;
}

/// 序列化一行 metadata：`  key: "value"`。
///
/// [key] 非法时抛 [ArgumentError]，避免生成解析器不认识的 metadata。
String formatBeancountMetadataLine(String key, String value) {
  if (!isValidMetadataKey(key)) {
    throw CodedArgumentError(
      CoreError(CoreErrorCode.invalidMetadataKey, {'key': key}),
    );
  }
  return '  $key: "${encodeBeancountString(value)}"';
}

/// 解析一行 metadata，返回 key 与解码后的值；不是 metadata 行时返回 null。
({String key, String value})? parseBeancountMetadataLine(String line) {
  final match = _metadataKeyPrefix.firstMatch(line);
  if (match == null) return null;
  var index = match.end;
  while (index < line.length && (line[index] == ' ' || line[index] == '\t')) {
    index++;
  }
  if (index >= line.length || line[index] != '"') return null;
  final parsed = parseBeancountQuotedString(line, index);
  if (parsed == null) return null;
  final rest = line.substring(parsed.end).trim();
  if (rest.isNotEmpty && !rest.startsWith(';')) return null;
  return (key: match[1]!, value: parsed.value);
}

/// 解码 [source] 中 [start] 处的反斜杠转义，返回内容与结束位置。
({String value, int end}) _decodeEscapeAt(String source, int start) {
  final next = start + 1;
  if (next >= source.length) return (value: r'\', end: next);
  final char = source[next];
  return switch (char) {
    r'\' => (value: r'\', end: next + 1),
    '"' => (value: '"', end: next + 1),
    'n' => (value: '\n', end: next + 1),
    'r' => (value: '\r', end: next + 1),
    't' => (value: '\t', end: next + 1),
    'b' => (value: '\b', end: next + 1),
    'f' => (value: '\f', end: next + 1),
    'u' => _decodeUnicodeEscape(source, next),
    _ => (value: '\\$char', end: next + 1),
  };
}

({String value, int end}) _decodeUnicodeEscape(String source, int uIndex) {
  if (uIndex + 4 >= source.length) return (value: r'\u', end: uIndex + 1);
  final hex = source.substring(uIndex + 1, uIndex + 5);
  final code = int.tryParse(hex, radix: 16);
  if (code == null) return (value: r'\u', end: uIndex + 1);
  return (value: String.fromCharCode(code), end: uIndex + 5);
}
