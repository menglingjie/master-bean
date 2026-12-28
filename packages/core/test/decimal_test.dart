import 'package:master_bean_core/master_bean_core.dart';
import 'package:test/test.dart';

void main() {
  group('Decimal', () {
    test('parse 各种字面量', () {
      expect(Decimal.parse('35').toPlainString(), '35');
      expect(Decimal.parse('-12.50').toPlainString(), '-12.50');
      expect(Decimal.parse('.5').toPlainString(), '0.5');
      expect(Decimal.parse('+3.25').toPlainString(), '3.25');
      expect(Decimal.parse('0.00').isZero, isTrue);
    });

    test('parse 拒绝非法输入', () {
      expect(() => Decimal.parse(''), throwsFormatException);
      expect(() => Decimal.parse('abc'), throwsFormatException);
      expect(() => Decimal.parse('1+2'), throwsFormatException);
      expect(() => Decimal.parse('1,000'), throwsFormatException);
    });

    test('parse 处理首尾空白、前导小数点与末尾小数点', () {
      expect(Decimal.parse(' 12.5 ').toPlainString(), '12.5');
      expect(Decimal.parse('-.5').toPlainString(), '-0.5');
      expect(Decimal.parse('+0.5').toPlainString(), '0.5');
      expect(Decimal.parse('5.').toPlainString(), '5');
      expect(Decimal.parse('-0.00').isZero, isTrue);
      expect(Decimal.parse('-0.00'), Decimal.parse('0'));
      expect(Decimal.parse('-0.00').hashCode, Decimal.parse('0').hashCode);
    });

    test('parse 拒绝只有符号、小数点和科学计数法等写法', () {
      for (final input in [
        '.',
        '+',
        '-',
        '+.',
        '-.',
        '1..2',
        '1.2.3',
        '1e3',
        '1E-3',
        'NaN',
        'Infinity',
        '0x10',
      ]) {
        expect(
          () => Decimal.parse(input),
          throwsFormatException,
          reason: input,
        );
      }
    });

    test('精确加减，无浮点误差', () {
      final r = Decimal.parse('0.1') + Decimal.parse('0.2');
      expect(r.toPlainString(), '0.3');
      final s = Decimal.parse('100') - Decimal.parse('35.5');
      expect(s.toPlainString(), '64.5');
      expect((Decimal.parse('35') + Decimal.parse('-35')).isZero, isTrue);
    });

    test('相等与比较忽略 scale', () {
      expect(Decimal.parse('1.50'), Decimal.parse('1.5'));
      expect(Decimal.parse('1.5').hashCode, Decimal.parse('1.50').hashCode);
      expect(Decimal.parse('2').compareTo(Decimal.parse('10.1')) < 0, isTrue);
    });

    test('精确乘法与 scale', () {
      expect(
        (Decimal.parse('100') * Decimal.parse('1500.00')).toPlainString(),
        '150000.00',
      );
      expect(
        (Decimal.parse('0.1') * Decimal.parse('0.2')).toPlainString(),
        '0.02',
      );
      expect(
        (Decimal.parse('-1.25') * Decimal.parse('2')).toPlainString(),
        '-2.50',
      );
    });

    test('除法按指定精度四舍五入', () {
      expect(
        Decimal.parse('1').divide(Decimal.parse('3'), scale: 4).toPlainString(),
        '0.3333',
      );
      expect(
        Decimal.parse('2').divide(Decimal.parse('3'), scale: 4).toPlainString(),
        '0.6667',
      );
      expect(
        Decimal.parse('1000')
            .divide(Decimal.parse('1.25'), scale: 4)
            .toPlainString(),
        '800.0000',
      );
      expect(
        Decimal.parse('-1')
            .divide(Decimal.parse('2'), scale: 0)
            .toPlainString(),
        '-1',
      );
      expect(
        () => Decimal.parse('1').divide(Decimal.parse('0')),
        throwsArgumentError,
      );
    });

    test('round 支持增减小数位与正负 half-up', () {
      expect(Decimal.parse('1.23456').round(4).toPlainString(), '1.2346');
      expect(Decimal.parse('1.25').round(1).toPlainString(), '1.3');
      expect(Decimal.parse('-1.25').round(1).toPlainString(), '-1.3');
      expect(Decimal.parse('1.2').round(3).toPlainString(), '1.200');
    });

    test('负数除法与 half-up 远离零舍入', () {
      expect(
        Decimal.parse('-1').divide(Decimal.parse('3'), scale: 4).toPlainString(),
        '-0.3333',
      );
      expect(
        Decimal.parse('1').divide(Decimal.parse('-3'), scale: 4).toPlainString(),
        '-0.3333',
      );
      expect(
        Decimal.parse('-2').divide(Decimal.parse('3'), scale: 4).toPlainString(),
        '-0.6667',
      );
      expect(
        Decimal.parse('-1').divide(Decimal.parse('2'), scale: 0).toPlainString(),
        '-1',
      );
      expect(
        Decimal.parse('1').divide(Decimal.parse('2'), scale: 0).toPlainString(),
        '1',
      );
      expect(
        Decimal.parse('1').divide(Decimal.parse('3')).toPlainString(),
        '0.333333',
      );
    });

    test('divide 与 round 校验负数精度参数', () {
      final divideError = () {
        try {
          Decimal.fromInt(1).divide(Decimal.fromInt(2), scale: -1);
        } on Object catch (error) {
          return error;
        }
        fail('应抛出 ArgumentError');
      }();
      expect(divideError, isA<ArgumentError>());
      expect(
        (divideError as CoreStructuredError).coreError.code,
        CoreErrorCode.cannotBeNegative,
      );

      final roundError = () {
        try {
          Decimal.parse('1.25').round(-1);
        } on Object catch (error) {
          return error;
        }
        fail('应抛出 ArgumentError');
      }();
      expect(roundError, isA<ArgumentError>());
      expect(
        (roundError as CoreStructuredError).coreError.code,
        CoreErrorCode.cannotBeNegative,
      );
    });

    test('除以零返回结构化除零错误', () {
      try {
        Decimal.fromInt(1).divide(Decimal.fromInt(0));
        fail('应抛出 ArgumentError');
      } on ArgumentError catch (error) {
        expect(error, isA<CoreStructuredError>());
        expect(
          (error as CoreStructuredError).coreError.code,
          CoreErrorCode.divisorCannotBeZero,
        );
      }
    });

    test('round 到整数位与负数边界', () {
      expect(Decimal.parse('1.5').round(0).toPlainString(), '2');
      expect(Decimal.parse('2.5').round(0).toPlainString(), '3');
      expect(Decimal.parse('-1.5').round(0).toPlainString(), '-2');
      expect(Decimal.parse('-0.5').round(0).toPlainString(), '-1');
      expect(Decimal.parse('0.49').round(0).toPlainString(), '0');
    });

    test('toPlainString 支持补零与负数', () {
      expect(Decimal.parse('35').toPlainString(minScale: 2), '35.00');
      expect(Decimal.parse('-0.05').toPlainString(minScale: 4), '-0.0500');
      expect(Decimal.parse('0.05').toPlainString(), '0.05');
      expect(Decimal.parse('-0.5').toPlainString(minScale: 2), '-0.50');
    });
  });
}
