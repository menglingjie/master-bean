import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  group('encodeBeancountString', () {
    test('普通文本保持原样', () {
      expect(encodeBeancountString('午餐'), '午餐');
      expect(encodeBeancountString('Buy food'), 'Buy food');
    });

    test('转义反斜杠与双引号', () {
      expect(encodeBeancountString(r'说"你好"'), r'说\"你好\"');
      expect(encodeBeancountString('路径 C:\\temp'), r'路径 C:\\temp');
    });

    test('换行编码为转义序列，保持单行', () {
      expect(encodeBeancountString('现金\n2026-01-02'), r'现金\n2026-01-02');
    });

    test('回车与制表符也转义', () {
      expect(encodeBeancountString('a\rb'), r'a\rb');
      expect(encodeBeancountString('a\tb'), r'a\tb');
    });
  });

  group('decodeBeancountString', () {
    test('还原转义序列', () {
      expect(decodeBeancountString(r'说\"你好\"'), '说"你好"');
      expect(decodeBeancountString(r'路径 C:\\temp'), '路径 C:\\temp');
      expect(decodeBeancountString(r'a\nb'), 'a\nb');
      expect(decodeBeancountString(r'a\\"b'), 'a\\"b');
    });
  });

  group('round-trip', () {
    test('encode 与 decode 互逆', () {
      for (final value in [
        '午餐',
        r'说"你好"',
        '现金\n2026-01-02 open Assets:Fake',
        'a\tb\r\nc',
        r'C:\temp\"quoted"',
      ]) {
        expect(decodeBeancountString(encodeBeancountString(value)), value);
      }
    });
  });

  group('parseBeancountQuotedString', () {
    test('支持转义引号', () {
      const line = '"他说\\"你好\\""';
      final parsed = parseBeancountQuotedString(line, 0);
      expect(parsed, isNotNull);
      expect(parsed!.value, '他说"你好"');
      expect(parsed.end, line.length);
    });

    test('未闭合返回 null', () {
      expect(parseBeancountQuotedString('"abc', 0), isNull);
    });
  });

  group('parseBeancountQuotedStrings', () {
    test('扫描交易头中的两个字符串', () {
      final strings = parseBeancountQuotedStrings(
        r'2026-01-01 * "麦当劳" "午餐 \"特价\""',
      );
      expect(strings, ['麦当劳', '午餐 "特价"']);
    });
  });

  group('formatBeancountMetadataLine / parseBeancountMetadataLine', () {
    test('往返', () {
      const key = 'name';
      const value = '现金\n2026-01-02 open Assets:Fake';
      final line = formatBeancountMetadataLine(key, value);
      expect(line, r'  name: "现金\n2026-01-02 open Assets:Fake"');
      final parsed = parseBeancountMetadataLine(line);
      expect(parsed, isNotNull);
      expect(parsed!.key, 'name');
      expect(parsed.value, value);
    });

    test('非法 key 抛 ArgumentError', () {
      expect(
        () => formatBeancountMetadataLine('Name', 'x'),
        throwsArgumentError,
      );
      expect(() => formatBeancountMetadataLine('9x', 'x'), throwsArgumentError);
    });

    test('行尾注释不影响解析', () {
      final parsed = parseBeancountMetadataLine(r'  name: "银行" ; 备注');
      expect(parsed, isNotNull);
      expect(parsed!.value, '银行');
    });
  });
}
