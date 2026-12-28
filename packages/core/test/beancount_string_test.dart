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

    test('退格、换页、其他控制字符与 DEL 编码为转义', () {
      expect(encodeBeancountString('a\bb\fc'), r'a\bb\fc');
      expect(encodeBeancountString('\u0001\u001f\u007f'), r'\u0001\u001f\u007f');
      // 非 ASCII 可打印字符保持原样
      expect(encodeBeancountString('中文😀'), '中文😀');
    });
  });

  group('decodeBeancountString', () {
    test('还原转义序列', () {
      expect(decodeBeancountString(r'说\"你好\"'), '说"你好"');
      expect(decodeBeancountString(r'路径 C:\\temp'), '路径 C:\\temp');
      expect(decodeBeancountString(r'a\nb'), 'a\nb');
      expect(decodeBeancountString(r'a\\"b'), 'a\\"b');
    });

    test('未知转义与末尾单独反斜杠保持原文，不丢数据', () {
      expect(decodeBeancountString(r'a\qb'), r'a\qb');
      expect(decodeBeancountString(r'end\'), r'end\');
      expect(decodeBeancountString(r'\u4e2d'), '中');
      expect(decodeBeancountString(r'\uZZZZ'), r'\uZZZZ');
      expect(decodeBeancountString(r'\u12'), r'\u12');
    });

    test('换页、退格与 Unicode 控制字符可逆', () {
      for (final value in ['a\bb\fc', '\u0001\u001f\u007f', '中文😀']) {
        expect(decodeBeancountString(encodeBeancountString(value)), value);
      }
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

    test('非法起始位置或非引号字符返回 null', () {
      expect(parseBeancountQuotedString('"abc"', -1), isNull);
      expect(parseBeancountQuotedString('"abc"', 5), isNull);
      expect(parseBeancountQuotedString('"abc"', 1), isNull);
      expect(parseBeancountQuotedString('', 0), isNull);
    });
  });

  group('parseBeancountQuotedStrings', () {
    test('扫描交易头中的两个字符串', () {
      final strings = parseBeancountQuotedStrings(
        r'2026-01-01 * "麦当劳" "午餐 \"特价\""',
      );
      expect(strings, ['麦当劳', '午餐 "特价"']);
    });

    test('跳过未闭合引号而不抛异常', () {
      expect(parseBeancountQuotedStrings('2026-01-01 * "abc'), isEmpty);
      expect(
        parseBeancountQuotedStrings(r'2026-01-01 * "ok" "dangling'),
        ['ok'],
      );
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

    test('metadata key 校验字母开头、允许下划线与短横线', () {
      for (final key in ['a', 'name', 'a_b-1', 'aB9']) {
        expect(isValidMetadataKey(key), isTrue, reason: key);
      }
      for (final key in ['', 'A', '_a', '1a', 'a b', 'a.b', '公司']) {
        expect(isValidMetadataKey(key), isFalse, reason: key);
      }
    });

    test('解析 metadata 支持制表符并拒绝非法行', () {
      expect(parseBeancountMetadataLine('\tname:\t"银行"')?.value, '银行');
      expect(parseBeancountMetadataLine('name: "银行"'), isNull); // 无缩进
      expect(parseBeancountMetadataLine('  Name: "银行"'), isNull);
      expect(parseBeancountMetadataLine('  name: 银行'), isNull); // 无引号
      expect(parseBeancountMetadataLine('  name: "银行'), isNull); // 未闭合
      expect(parseBeancountMetadataLine('  name: "银行" 拖尾'), isNull);
      expect(parseBeancountMetadataLine('  name: "银行" ; 注'), isNotNull);
    });
  });
}
